//  Levada: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 Levada contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  LVRuntime: ties the pure logic (LVPerformanceCore, LVLibraryCore) to Madeira: this device, the
//  launch, the guard's memory, and the list of games the shell draws.

import Combine
import Metal
#if canImport(MetalFX) && !targetEnvironment(simulator)
import MetalFX
#endif
import SwiftUI
import UIKit

enum LVSettings {
    static let shellKey = "levada.shell"
    static let engineKey = "levada.engine"
    static let guardKey = "levada.guard"
    static let sortKey = "levada.sort"

    /// The shell is laid out for an iPad. An iPhone keeps Madeira's own pages.
    @MainActor static var shellAvailable: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static var engine: LVEngine {
        UserDefaults.standard.string(forKey: engineKey).flatMap(LVEngine.init(rawValue:)) ?? .stable
    }
}

extension LVDevice {
    private static let chipNow = LVChip.detect(gpu: MTLCreateSystemDefaultDevice()?.name, model: DeviceDiagnostics.machine())
    private static let memoryNow = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded(.up))

    @MainActor static var current: LVDevice {
        let pixels = ResolutionChoices.screen.pixels
        return LVDevice(chip: chipNow, memoryGB: memoryNow, maxHz: ProMotionIntent.panelMaxFPS,
                        width: Int(pixels.width), height: Int(pixels.height))
    }
}

/// The hooks Madeira calls (patches/): the lines of a launch, and how a run ended.
/// Called from the launch worker and from the log's queue, so everything here is locked.
enum LVLaunch {
    private static let lock = NSLock()

    static var guardState: LVGuard {
        lock.lock(); defer { lock.unlock() }
        return LVGuard.read(UserDefaults.standard.data(forKey: LVSettings.guardKey))
    }
    @discardableResult
    private static func change<T>(_ work: (inout LVGuard) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        var state = LVGuard.read(UserDefaults.standard.data(forKey: LVSettings.guardKey))
        let out = work(&state)
        UserDefaults.standard.set(state.data, forKey: LVSettings.guardKey)
        return out
    }

    /// LibraryEntry.applyEnvironment: what goes to MadeiraConfig.applyGame in place of the entry's own text.
    static func text(for entry: LibraryEntry) -> String? {
        let own = entry.gameConfigText
        let wanted = LVSettings.engine
        let path = entry.windowsPath
        let engine = change { state -> LVEngine in
            let engine = state.engine(for: path, wanted: wanted)
            state.launched(path, with: engine)
            return engine
        }
        LogStore.shared.log("[Levada] engine=\(engine.rawValue)" + (engine == wanted ? "" : " (wanted \(wanted.rawValue): it stopped with it before)"))
        return LVLaunchText.join(engine: engine, own: own, global: MadeiraConfig.all(),
                                 file: MadeiraConfig.parse(GameProfile(windowsPath: path).text))
    }

    /// AutoTune.ended and AutoTune.lastRunKilled.
    static func ended(_ windowsPath: String?, title: String, bad: Bool) {
        guard let windowsPath, !windowsPath.isEmpty else { return }
        if change({ $0.ended(windowsPath, bad: bad) }) {
            LogStore.shared.log("[Levada] \(title) stopped by itself with Turbo on: it starts with Stable from now on")
        }
    }

    static func forgive(_ windowsPath: String) { change { $0.forgive(windowsPath) } }
}

@MainActor enum LVProfiles {
    /// Wine Linux and the desktop have no Direct3D path these settings reach.
    static func available(for entry: LibraryEntry) -> Bool { entry.desktop != true && entry.bigPicture != true && !entry.runsOnWineLinux }

    static func mode(of entry: LibraryEntry) -> LVMode? {
        LVPlanner.mode(resolution: ResolutionChoices.resolve(entry.resolution), metalFX: entry.metalFXUpscale, fpsMode: entry.fpsMode, on: .current)
    }

    static func apply(_ mode: LVMode, to entry: LibraryEntry) {
        let plan = LVPlanner.plan(mode, on: .current)
        edit(entry) {
            put(plan, on: &$0)
            // A mode's picture is larger than iOS's video model takes.
            if frames(of: $0) == .smart { put(.off, on: &$0) }
        }
        LogStore.shared.log("[Levada] \(entry.title): \(mode.rawValue) = \(plan.resolution) x\(plan.metalFX ?? 1) \(plan.fps) fps")
    }

    static func frames(of entry: LibraryEntry) -> LVFrames {
        if entry.frameGeneration == true { return .metalFX }
        if LosslessScaling.enabled, LosslessScaling.shown(entry.losslessScaling) != nil { return .lossless }
        return VideoFrames.enabled && VideoFrames.shown(entry.videoFrames) > 0 ? .smart : .off
    }

    /// What this iPad can do; Lossless Scaling once it is set up in Settings.
    static var frameChoices: [LVFrames] {
        LVFrames.allCases.filter {
            switch $0 {
            case .off: return true
            case .metalFX: return interpolates
            case .smart: return VideoFrames.enabled
            case .lossless: return LosslessScaling.enabled && LosslessSetupModel.shared.setup.usable
            }
        }
    }
    private static let interpolates: Bool = {
        #if canImport(MetalFX) && !targetEnvironment(simulator)
        if #available(iOS 26.0, *), let device = MTLCreateSystemDefaultDevice() { return MTLFXFrameInterpolatorDescriptor.supportsDevice(device) }
        #endif
        return false
    }()

    static func apply(_ frames: LVFrames, to entry: LibraryEntry) {
        edit(entry) {
            let before = Self.frames(of: $0)
            put(frames, on: &$0)
            if frames == .smart { put(LVPlanner.smartPlan(on: .current), on: &$0) }
            // The small picture was for the video model only.
            else if before == .smart { put(LVPlanner.plan(.smooth, on: .current), on: &$0) }
        }
        LogStore.shared.log("[Levada] \(entry.title): added frames = \(frames.rawValue)")
    }

    // Touch controls: Madeira's own sticks, buttons and layout editor (TouchControlPresets.swift).

    /// The layout this game starts with; nil turns the touch controls off and keeps the layout for next time.
    static func touch(_ layout: ControlPreset?, for entry: LibraryEntry) {
        edit(entry) {
            guard let layout else { $0.touchControls = false; return }
            guard !hasOwnControls($0) || keepControls(of: $0) != nil else { return }
            put(layout, on: &$0)
        }
        LogStore.shared.log("[Levada] \(entry.title): touch controls \(layout == nil ? "off" : "on")")
    }

    /// Opens the editor on this game's layout. A built-in one cannot be changed, so the game gets a copy of it.
    static func adjustTouch(for entry: LibraryEntry) {
        let presets = ControlPresetsModel.shared
        var layout: String?
        edit(entry) {
            let now = presets.store.resolvedID($0.controlLayout)
            if let now, !ControlPresetStore.isBuiltIn(now) { layout = now }
            else if hasOwnControls($0) { layout = keepControls(of: $0) }
            else { layout = (now ?? presets.available.first?.id).flatMap { presets.copyQuietly($0) } }
            if let kept = layout.flatMap({ presets.store.preset($0) }) { put(kept, on: &$0) }
        }
        if let layout { OfflineLayoutEdit.start(layout) }
    }

    /// Controls edited in the game that no layout holds: another layout would replace them.
    private static func hasOwnControls(_ entry: LibraryEntry) -> Bool {
        ControlPresetsModel.shared.store.resolvedID(entry.controlLayout) == nil
            && (entry.controls?.isEmpty == false || entry.zones?.isEmpty == false)
    }
    private static func keepControls(of entry: LibraryEntry) -> String? {
        let presets = ControlPresetsModel.shared
        return presets.keepQuietly(controls: entry.controls ?? [], zones: entry.zones ?? []) ? presets.store.user.last?.id : nil
    }
    private static func put(_ layout: ControlPreset, on entry: inout LibraryEntry) {
        entry.controlLayout = layout.id
        entry.controls = ControlPresetStore.layout(of: layout, screen: ControlPresetsModel.currentScreen())
        entry.zones = ControlPresetStore.zones(of: layout)
        entry.touchControls = true
    }

    private static func put(_ plan: LVPlan, on entry: inout LibraryEntry) {
        entry.resolution = plan.resolution
        entry.metalFXUpscale = plan.metalFX
        entry.fpsMode = plan.fpsMode
    }

    /// One at a time, as Game details keeps them.
    private static func put(_ frames: LVFrames, on entry: inout LibraryEntry) {
        entry.frameGeneration = frames == .metalFX ? true : nil
        entry.videoFrames = VideoFrames.kept(frames == .smart ? 1 : 0)
        entry.losslessScaling = LosslessScaling.kept(frames == .lossless ? 1 : nil)
    }

    private static func edit(_ entry: LibraryEntry, _ change: (inout LibraryEntry) -> Void) {
        let model = LibraryModel.shared
        func stored() -> LibraryEntry? {
            model.entries.first { $0.id == entry.id || (entry.steamAppID != nil && $0.steamAppID == entry.steamAppID) }
        }
        func picture(_ e: LibraryEntry) -> [String] {
            [e.resolution, "\(e.metalFXUpscale ?? 1)", "\(e.fpsMode)", "\(e.frameGeneration == true)", "\(e.videoFrames ?? -1)", "\(e.losslessScaling ?? -1)"]
        }
        var wanted = stored() ?? entry
        change(&wanted)
        model.save(wanted)
        // A game's first save also takes Madeira's recommended fields for it (GameRecommendations.prepare). The player just
        // chose, so the picture's fields are set again.
        guard var now = stored(), picture(now) != picture(wanted) else { return }
        now.resolution = wanted.resolution
        now.metalFXUpscale = wanted.metalFXUpscale
        now.fpsMode = wanted.fpsMode
        now.frameGeneration = wanted.frameGeneration
        now.videoFrames = wanted.videoFrames
        now.losslessScaling = wanted.losslessScaling
        model.save(now)
    }
}

extension LVMode {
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

extension LVFrames {
    var title: String {
        switch self {
        case .off: return L("No added frames")
        case .metalFX: return L("MetalFX frames, 2×")
        case .smart: return L("AI frames, 30 → 60")
        case .lossless: return L("Lossless Scaling, 2×")
        }
    }
    var note: String {
        switch self {
        case .off: return L("Only what the game draws")
        case .metalFX: return L("Any resolution. Ignores the FPS limit.")
        case .smart: return L("Lowers the resolution to 720p or less")
        case .lossless: return L("Your own copy from Steam")
        }
    }
}

extension LVPlan {
    /// "1152 × 800 → 2304 × 1600 · 60 FPS"
    var summary: String {
        "\(width) × \(height)" + (metalFX == nil ? "" : " → \(outputWidth) × \(outputHeight)") + " · \(fps) FPS"
    }
}

extension LVEngine {
    var title: String {
        switch self {
        case .original: return L("Madeira original")
        case .stable: return L("Stable")
        case .turbo: return L("Turbo (experimental)")
        }
    }
}

/// The games the shell draws: every store's installed games and the Steam account's other ones.
@MainActor final class LVGames: ObservableObject {
    static let shared = LVGames()
    @Published private(set) var cards: [LVCard] = []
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
            LVCard(id: game.id, title: game.entry.title, steamID: game.entry.steamAppID, installed: true, played: game.played,
                   minutes: game.entry.steamAppID.flatMap { steam.playtime[$0]?.minutes } ?? 0,
                   bytes: game.entry.steamAppID.flatMap { sizes[$0] ?? nil })
        }
        let others = owned.map { game -> LVCard in
            let time = steam.playtime[game.id]
            return LVCard(id: "steam:\(game.id)", title: game.name, steamID: game.id, installed: false,
                          played: time.flatMap { $0.lastPlayed > 0 ? Date(timeIntervalSince1970: TimeInterval($0.lastPlayed)) : nil },
                          minutes: time?.minutes ?? 0, bytes: game.installBytes)
        }
        let next = LVLibrary.merge(installed: installed, owned: others)
        if next != cards { cards = next } else { objectWillChange.send() }
    }
}

/// Which page of the shell is open; kept while other tabs show.
@MainActor final class LVShellModel: ObservableObject {
    static let shared = LVShellModel()
    enum Page: Hashable { case home, library }
    @Published var page: Page = .home

    /// The controller's B with nothing over the shell (LibraryView's rootBack).
    static func back() {
        guard LVSettings.shellAvailable, UserDefaults.standard.object(forKey: LVSettings.shellKey) as? Bool ?? true else { return }
        if shared.page != .home { shared.page = .home }
    }
}
