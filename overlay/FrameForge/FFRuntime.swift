//  frameforge: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 frameforge contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  FFRuntime: ties the pure logic (FFPerformanceCore, FFLibraryCore) to Madeira: this device, the
//  launch, the guard's memory, and the list of games the shell draws.

import Combine
import Metal
import SwiftUI
import UIKit

enum FFSettings {
    static let shellKey = "frameforge.shell"
    static let engineKey = "frameforge.engine"
    static let guardKey = "frameforge.guard"
    static let sortKey = "frameforge.sort"

    /// The shell is laid out for an iPad. An iPhone keeps Madeira's own pages.
    @MainActor static var shellAvailable: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static var engine: FFEngine {
        UserDefaults.standard.string(forKey: engineKey).flatMap(FFEngine.init(rawValue:)) ?? .stable
    }
}

extension FFDevice {
    private static let chipNow = FFChip.detect(gpu: MTLCreateSystemDefaultDevice()?.name, model: DeviceDiagnostics.machine())
    private static let memoryNow = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded(.up))

    @MainActor static var current: FFDevice {
        let pixels = ResolutionChoices.screen.pixels
        return FFDevice(chip: chipNow, memoryGB: memoryNow, maxHz: ProMotionIntent.panelMaxFPS,
                        width: Int(pixels.width), height: Int(pixels.height))
    }
}

/// The hooks Madeira calls (patches/): the lines of a launch, and how a run ended.
/// Called from the launch worker and from the log's queue, so everything here is locked.
enum FFLaunch {
    private static let lock = NSLock()

    static var guardState: FFGuard {
        lock.lock(); defer { lock.unlock() }
        return FFGuard.read(UserDefaults.standard.data(forKey: FFSettings.guardKey))
    }
    @discardableResult
    private static func change<T>(_ work: (inout FFGuard) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        var state = FFGuard.read(UserDefaults.standard.data(forKey: FFSettings.guardKey))
        let out = work(&state)
        UserDefaults.standard.set(state.data, forKey: FFSettings.guardKey)
        return out
    }

    /// LibraryEntry.applyEnvironment: what goes to MadeiraConfig.applyGame in place of the entry's own text.
    static func text(for entry: LibraryEntry) -> String? {
        let own = entry.gameConfigText
        let wanted = FFSettings.engine
        let path = entry.windowsPath
        let engine = change { state -> FFEngine in
            let engine = state.engine(for: path, wanted: wanted)
            state.launched(path, with: engine)
            return engine
        }
        LogStore.shared.log("[frameforge] engine=\(engine.rawValue)" + (engine == wanted ? "" : " (wanted \(wanted.rawValue): it stopped with it before)"))
        return FFLaunchText.join(engine: engine, own: own, global: MadeiraConfig.all(),
                                 file: MadeiraConfig.parse(GameProfile(windowsPath: path).text))
    }

    /// AutoTune.ended and AutoTune.lastRunKilled.
    static func ended(_ windowsPath: String?, title: String, bad: Bool) {
        guard let windowsPath, !windowsPath.isEmpty else { return }
        if change({ $0.ended(windowsPath, bad: bad) }) {
            LogStore.shared.log("[frameforge] \(title) stopped by itself with Turbo on: it starts with Stable from now on")
        }
    }

    static func forgive(_ windowsPath: String) { change { $0.forgive(windowsPath) } }
}

@MainActor enum FFProfiles {
    /// Wine Linux and the desktop have no Direct3D path these settings reach.
    static func available(for entry: LibraryEntry) -> Bool { entry.desktop != true && entry.bigPicture != true && !entry.runsOnWineLinux }

    static func mode(of entry: LibraryEntry) -> FFMode? {
        FFPlanner.mode(resolution: ResolutionChoices.resolve(entry.resolution), metalFX: entry.metalFXUpscale, fpsMode: entry.fpsMode, on: .current)
    }

    static func apply(_ mode: FFMode, to entry: LibraryEntry) {
        let plan = FFPlanner.plan(mode, on: .current)
        let model = LibraryModel.shared
        func stored() -> LibraryEntry? {
            model.entries.first { $0.id == entry.id || (entry.steamAppID != nil && $0.steamAppID == entry.steamAppID) }
        }
        func put(_ entry: LibraryEntry) -> LibraryEntry {
            var entry = entry
            entry.resolution = plan.resolution
            entry.metalFXUpscale = plan.metalFX
            entry.fpsMode = plan.fpsMode
            return entry
        }
        model.save(put(stored() ?? entry))
        // A game's first save also takes Madeira's recommended fields for it (GameRecommendations.prepare). The player just
        // picked a mode, so those three are set again.
        if let now = stored(), Self.mode(of: now) != mode { model.save(put(now)) }
        LogStore.shared.log("[frameforge] \(entry.title): \(mode.rawValue) = \(plan.resolution) x\(plan.metalFX ?? 1) \(plan.fps) fps")
    }
}

extension FFMode {
    var title: String {
        switch self {
        case .smooth: return L("Smooth")
        case .balanced: return L("Balanced")
        case .quality: return L("Quality")
        case .battery: return L("Battery saver")
        }
    }
    var symbol: String {
        switch self {
        case .smooth: return "hare.fill"
        case .balanced: return "circle.lefthalf.filled"
        case .quality: return "sparkles"
        case .battery: return "leaf.fill"
        }
    }
}

extension FFPlan {
    /// "1152 × 800 → 2304 × 1600 · 60 FPS"
    var summary: String {
        "\(width) × \(height)" + (metalFX == nil ? "" : " → \(outputWidth) × \(outputHeight)") + " · \(fps) FPS"
    }
}

extension FFEngine {
    var title: String {
        switch self {
        case .original: return L("Madeira original")
        case .stable: return L("Stable")
        case .turbo: return L("Turbo (experimental)")
        }
    }
}

/// The games the shell draws: every store's installed games and the Steam account's other ones.
@MainActor final class FFGames: ObservableObject {
    static let shared = FFGames()
    @Published private(set) var cards: [FFCard] = []
    /// Installed games by card id.
    private(set) var ready: [String: LibraryReadyGame] = [:]
    private var bag = Set<AnyCancellable>()

    private init() {
        let steam = SteamOwnedLibrary.shared
        let changes: [AnyPublisher<Void, Never>] = [
            NewLookGames.shared.$all.map { _ in () }.eraseToAnyPublisher(),
            steam.$owned.map { _ in () }.eraseToAnyPublisher(),
            steam.$otherGames.map { _ in () }.eraseToAnyPublisher(),
            steam.$playtime.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
        ]
        // A download's progress is in none of these, so it never rebuilds the list. These publishers fire before the
        // value is stored: reading waits for the next turn of the main loop.
        Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] in self?.rebuild() }
            .store(in: &bag)
        rebuild()
    }

    private func rebuild() {
        let steam = SteamOwnedLibrary.shared
        let all = NewLookGames.shared.all
        ready = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let owned = SteamOwnedLibrary.enabled ? steam.listed : []
        let sizes = Dictionary(owned.map { ($0.id, $0.installBytes) }, uniquingKeysWith: { first, _ in first })
        let installed = all.map { game in
            FFCard(id: game.id, title: game.entry.title, steamID: game.entry.steamAppID, installed: true, played: game.played,
                   minutes: game.entry.steamAppID.flatMap { steam.playtime[$0]?.minutes } ?? 0,
                   bytes: game.entry.steamAppID.flatMap { sizes[$0] ?? nil })
        }
        let others = owned.map { game -> FFCard in
            let time = steam.playtime[game.id]
            return FFCard(id: "steam:\(game.id)", title: game.name, steamID: game.id, installed: false,
                          played: time.flatMap { $0.lastPlayed > 0 ? Date(timeIntervalSince1970: TimeInterval($0.lastPlayed)) : nil },
                          minutes: time?.minutes ?? 0, bytes: game.installBytes)
        }
        let next = FFLibrary.merge(installed: installed, owned: others)
        if next != cards { cards = next } else { objectWillChange.send() }
    }
}

/// Which page of the shell is open; kept while other tabs show.
@MainActor final class FFShellModel: ObservableObject {
    static let shared = FFShellModel()
    enum Page: Hashable { case home, library }
    @Published var page: Page = .home

    /// The controller's B with nothing over the shell (LibraryView's rootBack).
    static func back() {
        guard FFSettings.shellAvailable, UserDefaults.standard.object(forKey: FFSettings.shellKey) as? Bool ?? true else { return }
        if shared.page != .home { shared.page = .home }
    }
}
