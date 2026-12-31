//  frameforge: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 frameforge contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  FFShell: the Big Picture shell, in place of the Library tab's first page on an iPad. Touch first; every
//  control is also in Madeira's controller highlight (PadHighlight), so a gamepad walks it like a console.
//  It starts nothing itself: Play and a game's page go through Madeira's own, with all their launch checks.

import SwiftUI
import UIKit

struct FFShell: View {
    let enableJIT: () -> Void
    let open: (LibraryEntry) -> Void
    let play: (LibraryEntry) -> Void
    var refresh: (() async -> Void)?
    var top = 0
    var add: () -> Void = {}
    var tab: (NewLookTab) -> Void = { _ in }

    @ObservedObject private var games = FFGames.shared
    @ObservedObject private var shell = FFShellModel.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.newLookHintsInset) private var hintsInset
    @State private var featuredID: String?
    @State private var storeGame: StoreGame?
    @State private var signingIn = false
    @State private var tuning = false

    struct StoreGame: Identifiable { let id: Int }

    /// The game behind the page: the one picked in the first row, else the one played last.
    private var featured: LibraryReadyGame? {
        if let featuredID, let game = games.ready[featuredID] { return game }
        return games.cards.first { $0.installed }.flatMap { games.ready[$0.id] }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 900
            VStack(spacing: 0) {
                FFTopBar(wide: wide, enableJIT: enableJIT, tab: tab, signIn: { signingIn = true }, tune: { tuning = true })
                switch shell.page {
                case .home:
                    FFHomePage(size: geo.size, featured: featured, top: top, actions: actions, refresh: refresh, bottom: hintsInset)
                case .library:
                    FFLibraryPage(size: geo.size, actions: actions, refresh: refresh, bottom: hintsInset)
                }
            }
            .background { FFBackdrop(entry: featured?.entry, dimmed: shell.page == .library) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .environment(\.colorScheme, .dark)
        .tint(FFStyle.accent)
        .onAppear { NewLookLibraryPage.load() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { NewLookLibraryPage.load() } }
        .onChange(of: top) { _, _ in featuredID = nil; shell.page = .home }
        // The controller on a cover of the first row shows that game behind the page.
        .onReceive(PadHighlight.shared.$focus) { id in
            if let card = FFShelf.card(of: id, row: "played"), games.ready[card] != nil { featuredID = card }
        }
        .sheet(item: $storeGame) { game in
            SteamGameSheet(appID: game.id) { entry in
                // The sheet closes first: a page pushed while it does is dropped.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { open(entry) }
            }
            .padSheet()
        }
        .sheet(isPresented: $signingIn) { SteamSignInView().padSheet() }
        .sheet(isPresented: $tuning) { FFPerformanceView().padSheet() }
    }

    private var actions: FFActions {
        FFActions(open: { card in
            if let game = games.ready[card.id] { open(game.entry) } else if let id = card.steamID { storeGame = StoreGame(id: id) }
        }, play: { play($0) }, page: { open($0) }, feature: { featuredID = $0 }, featured: featured?.id,
           signIn: { signingIn = true }, add: add, tab: tab, tune: { tuning = true })
    }
}

/// What a page of the shell can ask for.
struct FFActions {
    /// A card: an installed game's page, or Steam's sheet with Install.
    let open: (FFCard) -> Void
    let play: (LibraryEntry) -> Void
    let page: (LibraryEntry) -> Void
    let feature: (String) -> Void
    let featured: String?
    let signIn: () -> Void
    let add: () -> Void
    let tab: (NewLookTab) -> Void
    let tune: () -> Void
}

enum FFStyle {
    static let accent = Color(red: 0.10, green: 0.62, blue: 1.0)
    static let base = Color(red: 0.05, green: 0.07, blue: 0.10)
    static let panel = Color.white.opacity(0.10)
    static let play = LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 0.24), Color(red: 0.20, green: 0.60, blue: 0.20)],
                                     startPoint: .leading, endPoint: .trailing)
}

// MARK: - Behind the page

private struct FFBackdrop: View {
    let entry: LibraryEntry?
    let dimmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        FFStyle.base
            .overlay {
                if let entry {
                    ZStack {
                        if let source = LibraryCoverCache.Source.hero(entry) {
                            LibraryHomeArt(source: source) { LibraryHomeBlur(entry: entry) }
                        } else {
                            LibraryHomeBlur(entry: entry)
                        }
                    }
                    .id(entry.id)
                    .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .overlay {
                LinearGradient(colors: [FFStyle.base.opacity(0.75), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3))
                LinearGradient(colors: [FFStyle.base.opacity(0.85), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.7, y: 0.5))
                LinearGradient(colors: [.clear, FFStyle.base], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: UnitPoint(x: 0.5, y: 0.8))
                if dimmed { FFStyle.base.opacity(0.75) }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: entry?.id)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Bar

private struct FFTopBar: View {
    let wide: Bool
    let enableJIT: () -> Void
    let tab: (NewLookTab) -> Void
    let signIn: () -> Void
    let tune: () -> Void
    @ObservedObject private var shell = FFShellModel.shared
    @ObservedObject private var downloads = NewLookDownloads.shared

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                place("ff-tab-home", L("Home"), "house.fill", on: shell.page == .home) { shell.page = .home }
                place("ff-tab-library", L("Library"), "square.grid.2x2.fill", on: shell.page == .library) { shell.page = .library }
                place("ff-tab-store", L("Store"), "bag.fill") { tab(.stores) }
                place("ff-tab-downloads", L("Downloads"), "arrow.down.circle.fill", note: downloads.badge) { tab(.downloads) }
                Spacer(minLength: 8)
                if wide { NewLookStatusPill(enableJIT: enableJIT) }
                icon("ff-top-search", L("Search"), "magnifyingglass") { tab(.search) }
                icon("ff-top-tune", L("Performance"), "speedometer", action: tune)
                icon("ff-top-settings", L("Settings"), "gearshape.fill") { tab(.settings) }
                FFAccountButton(wide: wide, signIn: signIn, settings: { tab(.settings) })
                if wide { FFClock() }
            }
            if !wide { HStack { NewLookStatusPill(enableJIT: enableJIT); Spacer(); FFClock() } }
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func place(_ id: String, _ title: String, _ symbol: String, on: Bool = false, note: String? = nil,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                if wide || on { Text(title).lineLimit(1) }
                if let note { Text(verbatim: note).font(.caption.monospacedDigit()).foregroundStyle(FFStyle.accent) }
            }
            .font(.headline)
            .foregroundStyle(on ? Color.white : Color.white.opacity(0.7))
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background { if on { Capsule().fill(Color.white.opacity(0.18)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .padItem(id, capsule: true, press: action)
    }

    private func icon(_ id: String, _ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .padItem(id, capsule: true, press: action)
    }
}

/// Steam: who is signed in, or Sign In.
private struct FFAccountButton: View {
    let wide: Bool
    let signIn: () -> Void
    let settings: () -> Void
    /// Only whether someone is signed in: the library's other changes (a download's progress) do not redraw the bar.
    @State private var signedIn = SteamOwnedLibrary.shared.signedIn
    @State private var name: String?

    var body: some View {
        if SteamOwnedLibrary.enabled {
            let press = signedIn ? settings : signIn
            Button(action: press) {
                HStack(spacing: 8) {
                    Image(systemName: signedIn ? "person.crop.circle.fill.badge.checkmark" : "person.crop.circle.badge.plus")
                    if !signedIn { Text(L("Sign in to Steam")).lineLimit(1) } else if wide, let name { Text(verbatim: name).lineLimit(1) }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(maxWidth: 220, minHeight: 44).fixedSize(horizontal: true, vertical: false)
                .background(signedIn ? AnyShapeStyle(FFStyle.panel) : AnyShapeStyle(FFStyle.accent), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(signedIn ? L("Steam account") : L("Sign in to Steam"))
            .padItem("ff-top-account", capsule: true, press: press)
            .onReceive(SteamOwnedLibrary.shared.$signedIn.removeDuplicates()) { now in
                signedIn = now
                name = now ? SteamSignIn.accountName : nil
            }
        }
    }
}

private struct FFClock: View {
    @State private var battery: Float = -1
    @State private var charging = false
    var body: some View {
        TimelineView(.everyMinute) { time in
            HStack(spacing: 6) {
                Text(time.date, format: .dateTime.hour().minute()).monospacedDigit()
                if battery >= 0 {
                    Image(systemName: charging ? "battery.100percent.bolt" : "battery.\(Int((battery * 4).rounded()) * 25)percent")
                        .accessibilityLabel(Text(Double(battery), format: .percent.precision(.fractionLength(0))))
                }
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true; read() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification).receive(on: RunLoop.main)) { _ in read() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification).receive(on: RunLoop.main)) { _ in read() }
    }
    private func read() {
        battery = UIDevice.current.batteryLevel
        charging = [.charging, .full].contains(UIDevice.current.batteryState)
    }
}

// MARK: - Home

private struct FFHomePage: View {
    let size: CGSize
    let featured: LibraryReadyGame?
    let top: Int
    let actions: FFActions
    let refresh: (() async -> Void)?
    let bottom: CGFloat
    @ObservedObject private var games = FFGames.shared
    @ObservedObject private var pins = LibraryPins.shared

    private struct Row: Identifiable { let id: String; let title: String; let cards: [FFCard] }
    private var rows: [Row] {
        var rows: [Row] = []
        func row(_ id: String, _ title: String, _ cards: [FFCard]) {
            if !cards.isEmpty { rows.append(Row(id: id, title: title, cards: Array(cards.prefix(20)))) }
        }
        let all = games.cards
        row("played", L("Jump back in"), all.filter(\.installed))
        row("favorites", L("Favorites"), FFLibrary.query(all, filter: .favorites, sort: .name, search: "", favorites: Set(pins.ids)))
        row("install", L("Ready to install"), FFLibrary.query(all, filter: .notInstalled, sort: .playtime, search: "", favorites: []))
        return rows
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    Color.clear.frame(height: 0).id("ff-top")
                    if let featured {
                        FFHero(game: featured, minutes: games.cards.first { $0.id == featured.id }?.minutes ?? 0, actions: actions)
                            .padding(.horizontal, 32)
                            .padding(.top, max(16, size.height * 0.16))
                    } else {
                        FFWelcome(actions: actions).padding(.horizontal, 32).padding(.top, max(16, size.height * 0.12))
                    }
                    ForEach(rows) { row in
                        FFShelf(row: row.id, title: row.title, cards: row.cards, actions: actions, features: row.id == "played")
                    }
                    FFMore(actions: actions).padding(.horizontal, 32)
                }
                .padding(.bottom, 32 + bottom)
            }
            .modifier(FFRefresh(refresh: refresh))
            .onReceive(PadHighlight.shared.scrollRequest) { id in
                withAnimation(PadHighlight.animation) {
                    if let row = FFShelf.row(of: id) { reader.scrollTo("ff-box-" + row, anchor: .center) }
                    else if id.hasPrefix("ff-hero-") || id.hasPrefix("ff-tab-") || id.hasPrefix("ff-top-") { reader.scrollTo("ff-top", anchor: .top) }
                    else if id.hasPrefix("ff-more-") { reader.scrollTo("ff-more", anchor: .bottom) }
                }
            }
            .onChange(of: top) { _, _ in withAnimation { reader.scrollTo("ff-top", anchor: .top) } }
        }
        // The controller's highlight starts on Play.
        .task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            let pad = PadHighlight.shared
            guard !Task.isCancelled, PadHighlight.enabled, !pad.shown, pad.page == "library", featured != nil else { return }
            pad.move(to: "ff-hero-play", scroll: false)
        }
    }
}

private struct FFRefresh: ViewModifier {
    let refresh: (() async -> Void)?
    @ViewBuilder func body(content: Content) -> some View {
        if let refresh { content.refreshable { await refresh() } } else { content }
    }
}

private struct FFHero: View {
    let game: LibraryReadyGame
    let minutes: Int
    let actions: FFActions
    @ObservedObject private var pins = LibraryPins.shared

    private var note: String {
        minutes < 60 ? game.note : game.note + " · " + String(format: L("%@ hours"), (Double(minutes) / 60).formatted(.number.precision(.fractionLength(0...1))))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LibraryHomeLogo(entry: game.entry, size: CGSize(width: 340, height: 150))
            Text(note).font(.headline).foregroundStyle(.white.opacity(0.85))
            // One line where it fits, else the second buttons go under Play.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { playButton; others }
                VStack(alignment: .leading, spacing: 12) { playButton; HStack(spacing: 12) { others } }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var playButton: some View {
        Button { actions.play(game.entry) } label: {
            Label(L("Play"), systemImage: "play.fill").font(.title3.bold())
                .padding(.horizontal, 36).frame(minHeight: 56)
                .background(FFStyle.play, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padItem("ff-hero-play", menu: { actions.page(game.entry) }, alt: { actions.page(game.entry) }, capsule: true) { actions.play(game.entry) }
    }

    @ViewBuilder private var others: some View {
        if FFProfiles.available(for: game.entry) { FFModeButton(entry: game.entry) }
        LibraryHomePill(id: "ff-hero-page", title: L("Game Page"), symbol: "info.circle") { actions.page(game.entry) }
        let pinned = pins.pinned(game.id)
        LibraryHomeRound(id: "ff-hero-pin", symbol: pinned ? "star.fill" : "star",
                         label: pinned ? L("Remove from Favorites") : L("Add to Favorites")) { pins.toggle(game.id) }
    }
}

/// The game's performance mode: a menu for touch, the next mode for the controller's A.
struct FFModeButton: View {
    let entry: LibraryEntry
    var body: some View {
        let mode = FFProfiles.mode(of: entry)
        Menu {
            ForEach(FFMode.allCases) { item in
                Button { FFProfiles.apply(item, to: entry) } label: {
                    Label { Text(item.title); Text(verbatim: FFPlanner.plan(item, on: .current).summary) } icon: {
                        Image(systemName: item == mode ? "checkmark" : item.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: mode?.symbol ?? "slider.horizontal.3")
                Text(mode?.title ?? L("Custom")).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .fontWeight(.semibold).foregroundStyle(.white)
            .padding(.horizontal, 20).frame(minHeight: 50)
            .modifier(LibraryHomePanel(shape: Capsule()))
            .contentShape(Capsule())
        }
        .accessibilityLabel(L("Performance mode"))
        .accessibilityValue(mode?.title ?? L("Custom"))
        .padItem("ff-hero-mode", capsule: true) {
            FFProfiles.apply(mode.map { padNext(FFMode.allCases, after: $0) } ?? .balanced, to: entry)
        }
    }
}

/// Before there is a game.
private struct FFWelcome: View {
    let actions: FFActions
    @State private var signedIn = SteamOwnedLibrary.shared.signedIn
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("Your Steam library, on iPad")).font(.largeTitle.bold())
            Text(signedIn ? L("Pick a game below to install it.") : L("Sign in with your Steam account to see and install the games you own."))
                .font(.title3).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: 560, alignment: .leading)
            HStack(spacing: 12) {
                if !signedIn, SteamOwnedLibrary.enabled {
                    LibraryHomePill(id: "ff-hero-signin", title: L("Sign in to Steam"), symbol: "person.crop.circle.badge.plus", action: actions.signIn)
                }
                LibraryHomePill(id: "ff-hero-add", title: L("Add a Game"), symbol: "plus", action: actions.add)
            }
        }
        .onReceive(SteamOwnedLibrary.shared.$signedIn.removeDuplicates()) { signedIn = $0 }
    }
}

/// The last row: Valve's own Big Picture, adding a game, and the performance page.
private struct FFMore: View {
    let actions: FFActions
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                LibraryHomePill(id: "ff-more-bp", title: L("Steam's own Big Picture"), symbol: "tv") {
                    actions.page(LibraryEntry.bigPictureTarget(in: LibraryModel.shared.entries))
                }
                LibraryHomePill(id: "ff-more-add", title: L("Add a Game"), symbol: "plus", action: actions.add)
                LibraryHomePill(id: "ff-more-tune", title: L("Performance"), symbol: "speedometer", action: actions.tune)
            }
            .padding(.vertical, 6)
        }
        .scrollClipDisabled()
        .id("ff-more")
    }
}

/// One row of covers.
struct FFShelf: View {
    let row: String
    let title: String
    let cards: [FFCard]
    let actions: FFActions
    /// A tap first shows the game behind the page; a tap on the shown one opens it.
    var features = false

    private static let mark = "ff-row-"
    static func padID(_ row: String, _ card: String) -> String { mark + row + "|" + card }
    static func row(of id: String?) -> String? {
        guard let id, id.hasPrefix(mark), let end = id.firstIndex(of: "|") else { return nil }
        return String(id[id.index(id.startIndex, offsetBy: mark.count)..<end])
    }
    static func card(of id: String?, row: String) -> String? {
        let start = mark + row + "|"
        guard let id, id.hasPrefix(start) else { return nil }
        return String(id.dropFirst(start.count))
    }

    private let cover = CGSize(width: 142, height: 213)

    var body: some View {
        let ids = cards.map { Self.padID(row, $0.id) }
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.bold()).padding(.horizontal, 32).accessibilityAddTraits(.isHeader)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    ZStack(alignment: .leading) {
                        // A place for every cover, drawn or not, for the controller to scroll to: a lazy row has only the ones on screen.
                        HStack(spacing: 14) {
                            ForEach(ids, id: \.self) { Color.clear.frame(width: cover.width, height: 1).id("place-" + $0) }
                        }
                        .allowsHitTesting(false).accessibilityHidden(true)
                        LazyHStack(spacing: 14) {
                            ForEach(cards) { card in
                                FFCardButton(card: card, padID: Self.padID(row, card.id), grid: Self.mark + row,
                                             picked: features && actions.featured == card.id, actions: actions) { pressed(card) }
                                    .frame(width: cover.width, height: cover.height)
                            }
                        }
                    }
                    .padding(.horizontal, 32).padding(.vertical, 10)
                }
                .frame(height: cover.height + 20)
                .onReceive(PadHighlight.shared.scrollRequest) { id in
                    if ids.contains(id) { withAnimation(PadHighlight.animation) { reader.scrollTo("place-" + id, anchor: .center) } }
                }
            }
        }
        .id("ff-box-" + row)
        .onAppear { PadHighlight.shared.setGrid(Self.mark + row, ids: ids, columns: ids.count) }
        .onChange(of: ids) { _, now in PadHighlight.shared.setGrid(Self.mark + row, ids: now, columns: now.count) }
        .onDisappear { PadHighlight.shared.removeGrid(Self.mark + row) }
    }

    private func pressed(_ card: FFCard) {
        if features, actions.featured != card.id { actions.feature(card.id) } else { actions.open(card) }
    }
}

// MARK: - A game

struct FFCardButton: View {
    let card: FFCard
    let padID: String
    let grid: String
    var picked = false
    let actions: FFActions
    let press: () -> Void

    private var entry: LibraryEntry? { FFGames.shared.ready[card.id]?.entry }

    var body: some View {
        Button(action: press) { FFCover(card: card, entry: entry, picked: picked) }
            .buttonStyle(FFCardPress())
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contextMenu { menu }
            .padItem(padID, cornerRadius: 10, grid: grid, play: { start() }, menu: { actions.open(card) }, alt: { actions.open(card) }) { start() }
            .accessibilityLabel(card.title)
            .accessibilityValue(card.installed ? "" : L("Not installed"))
    }

    /// The controller's A: an installed game starts, another one opens Steam's sheet with Install.
    private func start() { if let entry { actions.play(entry) } else { actions.open(card) } }

    @ViewBuilder private var menu: some View {
        if let entry {
            Button { actions.play(entry) } label: { Label(L("Play"), systemImage: "play.fill") }
            Button { actions.page(entry) } label: { Label(L("Game Page"), systemImage: "info.circle") }
            if FFProfiles.available(for: entry) {
                Menu {
                    ForEach(FFMode.allCases) { mode in
                        Button { FFProfiles.apply(mode, to: entry) } label: { Label(mode.title, systemImage: mode.symbol) }
                    }
                } label: { Label(L("Performance mode"), systemImage: "speedometer") }
            }
        } else {
            Button { actions.open(card) } label: { Label(L("Install"), systemImage: "arrow.down.circle") }
        }
        let pinned = LibraryPins.shared.pinned(card.id)
        Button { LibraryPins.shared.toggle(card.id) } label: {
            Label(pinned ? L("Remove from Favorites") : L("Add to Favorites"), systemImage: pinned ? "star.slash" : "star")
        }
    }
}

private struct FFCardPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct FFCover: View {
    let card: FFCard
    let entry: LibraryEntry?
    let picked: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            FFStyle.panel
            // Under the art: it shows while the cover loads, and for a game without one.
            Text(card.title).font(.subheadline.weight(.semibold)).lineLimit(4).multilineTextAlignment(.center)
                .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity)
            if let entry {
                if entry.coverFile != nil || LibraryCoverCache.Source.entry(entry) != nil { LibraryArtwork(entry: entry) }
            } else if let id = card.steamID {
                LibraryCachedArtwork(source: .steam(id), glyph: nil).saturation(0.45).opacity(0.8)
            }
            if !card.installed, let id = card.steamID { FFInstallMark(appID: id).padding(8) }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(picked ? Color.white : Color.white.opacity(0.12), lineWidth: picked ? 3 : 0.5))
        .shadow(color: .black.opacity(0.4), radius: picked ? 12 : 4, y: picked ? 6 : 2)
    }
}

/// On a game that is not installed: a download arrow, or how far its download is. A view of its own,
/// so progress redraws this mark and not the row.
private struct FFInstallMark: View {
    let appID: Int
    @ObservedObject private var steam = SteamOwnedLibrary.shared
    var body: some View {
        let download = steam.downloads[appID]
        HStack(spacing: 6) {
            switch download?.state {
            case .active:
                Image(systemName: "arrow.down")
                Text(max(0, min(1, download?.progress.fraction ?? 0)), format: .percent.precision(.fractionLength(0))).monospacedDigit()
            case .queued: Image(systemName: "clock")
            case .paused: Image(systemName: "pause.fill")
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            case nil: Image(systemName: "arrow.down.to.line")
            }
        }
        .font(.caption.weight(.bold)).foregroundStyle(.white)
        .padding(.horizontal, 8).frame(minHeight: 26)
        .background(.black.opacity(0.65), in: Capsule())
    }
}

// MARK: - Library

private struct FFLibraryPage: View {
    let size: CGSize
    let actions: FFActions
    let refresh: (() async -> Void)?
    let bottom: CGFloat
    @ObservedObject private var games = FFGames.shared
    @ObservedObject private var pins = LibraryPins.shared
    @AppStorage(FFSettings.sortKey) private var sortName = FFSort.recent.rawValue
    @State private var filter = FFFilter.all
    @State private var search = ""
    @State private var shown: [FFCard] = []
    @FocusState private var typing: Bool

    private var sort: FFSort { FFSort(rawValue: sortName) ?? .recent }
    private static let grid = "ff-grid"
    private static func padID(_ card: FFCard) -> String { "ff-game-" + card.id }

    var body: some View {
        let side: CGFloat = 32, spacing: CGFloat = 16
        let columns = FFLibrary.columns(width: Double(size.width - side * 2), cover: 150, spacing: Double(spacing))
        let ids = shown.map(Self.padID)
        ScrollViewReader { reader in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    controls.id("ff-lib-top")
                    if shown.isEmpty { empty }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                        ForEach(shown) { card in
                            FFCardButton(card: card, padID: Self.padID(card), grid: Self.grid, actions: actions) { actions.open(card) }
                                .aspectRatio(2 / 3, contentMode: .fit)
                                .id(Self.padID(card))
                        }
                    }
                }
                .padding(.horizontal, side).padding(.top, 12).padding(.bottom, 32 + bottom)
            }
            .scrollDismissesKeyboard(.immediately)
            .modifier(FFRefresh(refresh: refresh))
            .onReceive(PadHighlight.shared.scrollRequest) { id in
                withAnimation(PadHighlight.animation) {
                    if id.hasPrefix("ff-game-") { reader.scrollTo(id, anchor: .center) }
                    else if id.hasPrefix("ff-") { reader.scrollTo("ff-lib-top", anchor: .top) }
                }
            }
        }
        .onAppear { update(); PadHighlight.shared.setGrid(Self.grid, ids: ids, columns: columns) }
        .onChange(of: ids) { _, now in PadHighlight.shared.setGrid(Self.grid, ids: now, columns: columns) }
        .onChange(of: columns) { _, now in PadHighlight.shared.setGrid(Self.grid, ids: ids, columns: now) }
        .onDisappear { PadHighlight.shared.removeGrid(Self.grid) }
        .onChange(of: games.cards) { _, _ in update() }
        .onChange(of: pins.ids) { _, _ in update() }
        .onChange(of: filter) { _, _ in update() }
        .onChange(of: sortName) { _, _ in update() }
        .onChange(of: search) { _, _ in update() }
    }

    private func update() {
        shown = FFLibrary.query(games.cards, filter: filter, sort: sort, search: search, favorites: Set(pins.ids))
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { filters; sorting; Spacer(minLength: 12); field.frame(width: 260) }
            VStack(alignment: .leading, spacing: 12) {
                field
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 12) { filters; sorting } }
            }
        }
    }

    private var filters: some View {
        HStack(spacing: 4) {
            ForEach(FFFilter.allCases) { item in
                let on = item == filter
                Button { filter = item } label: {
                    Text(title(item)).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background { if on { Capsule().fill(Color.white.opacity(0.22)) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .padItem("ff-filter-" + item.rawValue, capsule: true) { filter = item }
            }
        }
        .background(FFStyle.panel, in: Capsule())
    }

    private var sorting: some View {
        Menu {
            Picker(L("Sort by"), selection: $sortName) {
                ForEach(FFSort.allCases) { Text(title($0)).tag($0.rawValue) }
            }
        } label: {
            Label(title(sort), systemImage: "arrow.up.arrow.down").font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(.white)
                .padding(.horizontal, 14).frame(minHeight: 44).background(FFStyle.panel, in: Capsule())
        }
        .accessibilityLabel(L("Sort by"))
        .accessibilityValue(title(sort))
        .padItem("ff-sort", capsule: true) { sortName = padNext(FFSort.allCases, after: sort).rawValue }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("Search your games"), text: $search)
                .focused($typing).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 32, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Clear"))
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 44).background(FFStyle.panel, in: Capsule())
        .padItem("ff-field", capsule: true) { typing = true }
    }

    @ViewBuilder private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(games.cards.isEmpty ? L("No games yet. Sign in to Steam or add a game.") : L("No game matches."))
                .font(.headline).foregroundStyle(.white.opacity(0.75))
            if games.cards.isEmpty, SteamOwnedLibrary.enabled, !SteamOwnedLibrary.shared.signedIn {
                LibraryHomePill(id: "ff-empty-signin", title: L("Sign in to Steam"), symbol: "person.crop.circle.badge.plus", action: actions.signIn)
            }
        }
        .padding(.vertical, 32)
    }

    private func title(_ filter: FFFilter) -> String {
        switch filter {
        case .all: return L("All games")
        case .installed: return L("Installed")
        case .notInstalled: return L("Not installed")
        case .favorites: return L("Favorites")
        }
    }
    private func title(_ sort: FFSort) -> String {
        switch sort {
        case .recent: return L("Recently played")
        case .name: return L("Name")
        case .playtime: return L("Playtime")
        case .size: return L("Size")
        }
    }
}
