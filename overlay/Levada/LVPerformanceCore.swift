//  Levada: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 Levada contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  LVPerformanceCore: which chip this is, what a performance mode means on it, and which engine
//  switches a launch gets. Foundation only, so tests/ compiles and runs it on Linux.

import Foundation

/// The chip, as far as the profiles need it.
enum LVChip: Equatable {
    /// Apple M-series, by generation (M2 = 2).
    case m(Int)
    /// An A-series chip, or one this version cannot name.
    case other(String)

    var generation: Int { if case .m(let n) = self { return n } else { return 0 } }
    var name: String {
        switch self {
        case .m(let n): return "Apple M\(n)"
        case .other(let name): return name
        }
    }

    /// `gpu`: MTLDevice.name ("Apple M2 GPU"), which names chips newer than this file.
    /// `model`: hw.machine ("iPad14,5"), for when Metal says something else.
    static func detect(gpu: String?, model: String) -> LVChip {
        if let gpu {
            let words = gpu.split(separator: " ").map(String.init)
            for word in words where word.count >= 2 && word.first == "M" {
                if let n = Int(word.dropFirst()), n > 0 { return .m(n) }
            }
            if words.count >= 2, words[0] == "Apple", words[1].first == "A", Int(words[1].dropFirst().prefix(2)) != nil {
                return .other(words.dropLast(words.last == "GPU" ? 1 : 0).joined(separator: " "))
            }
        }
        if let n = generations[model] { return .m(n) }
        return .other(model.isEmpty ? "Unknown" : model)
    }

    private static let generations: [String: Int] = {
        var out: [String: Int] = [:]
        func add(_ major: Int, _ minors: ClosedRange<Int>, _ generation: Int) { for m in minors { out["iPad\(major),\(m)"] = generation } }
        add(13, 4...11, 1); add(13, 16...17, 1)     // iPad Pro 2021, iPad Air 5
        add(14, 3...6, 2); add(14, 8...11, 2)       // iPad Pro 2022, iPad Air 2024
        add(15, 3...6, 3)                           // iPad Air 2025
        add(16, 3...6, 4)                           // iPad Pro 2024
        add(17, 1...4, 5)                           // iPad Pro 2025
        return out
    }()
}

/// What the profiles are worked out from.
struct LVDevice: Equatable {
    var chip: LVChip
    /// Installed memory in GB, rounded.
    var memoryGB: Int
    /// The panel's highest refresh rate.
    var maxHz: Int
    /// The screen in landscape, in pixels.
    var width: Int
    var height: Int

    /// M2 and later is what Levada is tuned for.
    var supported: Bool { chip.generation >= 2 }
}

/// A one-tap performance mode.
enum LVMode: String, CaseIterable, Codable, Identifiable {
    case smooth, balanced, quality, battery
    var id: String { rawValue }
}

/// What a mode sets on a game: the three fields of its library entry.
struct LVPlan: Equatable {
    var width: Int
    var height: Int
    /// 1.5 or 2, nil for off (the only factors Madeira's MetalFX path takes).
    var metalFX: Double?
    /// LibraryEntry.fpsMode: 1 = 60, 3 = 30, 4 = 40.
    var fpsMode: Int

    var resolution: String { "\(width)x\(height)" }
    var outputWidth: Int { Int((Double(width) * (metalFX ?? 1)).rounded()) }
    var outputHeight: Int { Int((Double(height) * (metalFX ?? 1)).rounded()) }
    var fps: Int { fpsMode == 3 ? 30 : fpsMode == 4 ? 40 : 60 }
}

enum LVPlanner {
    /// The pixels a game draws, before MetalFX. Starting points by GPU generation, not measurements:
    /// the same sizes the player finds in Madeira's own resolution menu, in the screen's shape.
    static func budget(_ mode: LVMode, generation: Int, memoryGB: Int) -> Int {
        let p540 = 944 * 656, p720 = 1280 * 720, p900 = 1600 * 900, p1080 = 1920 * 1080, p1200 = 1920 * 1200, p1440 = 2560 * 1440
        let sizes: (smooth: Int, balanced: Int, quality: Int)
        switch generation {
        case ..<2: sizes = (p540, p720, p900)
        case 2: sizes = (p720, p900, p1080)
        case 3: sizes = (p720, p1080, p1200)
        default: sizes = (p900, p1080, p1440)
        }
        let wanted: Int
        switch mode {
        case .smooth: wanted = sizes.smooth
        case .balanced: wanted = sizes.balanced
        case .quality: wanted = sizes.quality
        case .battery: wanted = min(sizes.smooth, p720)
        }
        // Windows, the game and its textures share one app's memory. Under 12 GB, larger targets cost what the game needs.
        return memoryGB < 12 ? min(wanted, p1200) : wanted
    }

    static func plan(_ mode: LVMode, on device: LVDevice) -> LVPlan {
        // Never more than the panel has: an iPad mini or 11-inch screen is smaller than 1440p's pixels.
        let wanted = budget(mode, generation: device.chip.generation, memoryGB: device.memoryGB)
        let panel = device.width * device.height
        let size = shape(width: device.width, height: device.height, pixels: panel > 0 ? min(wanted, panel) : wanted)
        // The largest factor whose picture still fits the panel: more would be scaled down again.
        let factor = [2.0, 1.5].first {
            Double(size.width) * $0 <= Double(device.width) * 1.02 && Double(size.height) * $0 <= Double(device.height) * 1.02
        }
        let fps: Int
        switch mode {
        case .smooth, .balanced: fps = 1
        // 40 is even only on a 120 Hz panel (three refreshes a frame). From M4 on, 60.
        case .quality: fps = device.chip.generation < 4 && device.maxHz >= 120 ? 4 : 1
        case .battery: fps = 3
        }
        return LVPlan(width: size.width, height: size.height, metalFX: factor, fpsMode: fps)
    }

    /// The screen's shape at about `pixels`, both sides multiples of 8 and inside what Madeira accepts
    /// (LibraryEntry.validate: at most 4096 wide and high).
    static func shape(width: Int, height: Int, pixels: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (1280, 720) }
        let aspect = Double(max(width, height)) / Double(min(width, height))
        let h = Int(((Double(pixels) / aspect).squareRoot() / 8).rounded()) * 8
        let w = Int((Double(h) * aspect / 8).rounded()) * 8
        return (min(max(w, 320), 4096), min(max(h, 240), 4096))
    }

    /// The mode a game's own settings amount to, or nil when they are the player's own mix.
    static func mode(resolution: String, metalFX: Double?, fpsMode: Int, on device: LVDevice) -> LVMode? {
        LVMode.allCases.first {
            let plan = plan($0, on: device)
            return plan.resolution == resolution && plan.metalFX == metalFX && plan.fpsMode == fpsMode
        }
    }
}

/// Pictures added between the game's own. Madeira has three ways to make them; a game uses one at a time.
enum LVFrames: String, CaseIterable, Codable, Identifiable {
    /// `metalFX`: MetalFX's interpolator, at any size. `smart`: iOS's video model, up to 1280 x 720. `lossless`: the
    /// player's own copy of Lossless Scaling.
    case off, metalFX, smart, lossless
    var id: String { rawValue }

    /// The next choice for the controller's button.
    static func next(after current: LVFrames, in choices: [LVFrames]) -> LVFrames {
        guard let i = choices.firstIndex(of: current) else { return choices.first ?? .off }
        return choices[(i + 1) % choices.count]
    }
}

extension LVPlanner {
    /// What `smart` needs: iOS takes the picture that goes to the screen, so MetalFX's enlargement has to be off and the
    /// game's own size inside 1280 x 720. 30 from the game, shown as 60.
    static func smartPlan(on device: LVDevice) -> LVPlan {
        let most = (width: 1280, height: 720)
        var size = shape(width: device.width, height: device.height, pixels: most.width * most.height)
        if size.width > most.width || size.height > most.height {
            let aspect = Double(size.width) / Double(size.height)
            let height = min(Double(most.height), Double(most.width) / aspect)
            size = (Int(height * aspect / 8) * 8, Int(height / 8) * 8)
        }
        return LVPlan(width: size.width, height: size.height, metalFX: nil, fpsMode: 3)
    }
}

/// How many of Madeira's optional engine switches a launch gets.
enum LVEngine: String, CaseIterable, Codable, Identifiable {
    /// Madeira exactly as its authors ship it.
    case original
    /// Only the switch that moves housekeeping threads off the performance cores.
    case stable
    /// Also Madeira's opt-in speed switches, which its authors have not turned on for everyone.
    case turbo
    var id: String { rawValue }

    /// Config lines in the order they are written. Every key is documented in Madeira's own catalog.
    var lines: [(key: String, value: String)] {
        switch self {
        case .original: return []
        case .stable: return [("env.MADEIRA_ECO_NATIVE", "1")]
        case .turbo: return LVEngine.stable.lines + [
            ("env.MADEIRA_FEX_APPLE_FEATURES", "1"),   // CSSC / FRINTTS where the CPU has them
            ("env.MADEIRA_FEX_FAST_LOCKS", "1"),       // uncontended critical sections stay in translated code
            ("env.MADEIRA_EMU_RET_FASTPATH", "1"),
            ("env.MADEIRA_SENDPORT_CACHE", "1"),
        ]
        }
    }

    /// The lines to put before the game's own. A key the player (or a Madeira recommendation) already
    /// sets, for this game or in madeira.cfg, is left out: Levada never overrides a choice.
    func lines(without taken: Set<String>) -> [String] {
        // MADEIRA_CS_X64 does the fast locks' job another way, and Madeira takes only one of the two.
        let taken = taken.contains("env.MADEIRA_CS_X64") ? taken.union(["env.MADEIRA_FEX_FAST_LOCKS"]) : taken
        return lines.filter { !taken.contains($0.key) }.map { "\($0.key) = \($0.value)" }
    }
}

/// Remembers which games stopped with Turbo on, and keeps Turbo from them.
struct LVGuard: Codable, Equatable {
    struct Record: Codable, Equatable {
        /// The engine the last launch really used.
        var engine: LVEngine
        /// Set when a Turbo run stopped by itself: this game launches with `stable` until the player tries again.
        var demoted: Date?
        /// Turbo runs in a row that ended well.
        var good = 0
    }
    /// By the game's Windows path, lowercased.
    private(set) var games: [String: Record] = [:]

    static func key(_ path: String) -> String { path.lowercased() }

    /// The engine a launch gets.
    func engine(for path: String, wanted: LVEngine) -> LVEngine {
        guard wanted == .turbo, games[Self.key(path)]?.demoted != nil else { return wanted }
        return .stable
    }

    mutating func launched(_ path: String, with engine: LVEngine) {
        var record = games[Self.key(path)] ?? Record(engine: engine)
        record.engine = engine
        games[Self.key(path)] = record
    }

    /// The run is over. Returns true when this took Turbo away from the game.
    @discardableResult
    mutating func ended(_ path: String, bad: Bool, at now: Date = Date()) -> Bool {
        guard var record = games[Self.key(path)], record.engine == .turbo else { return false }
        defer { games[Self.key(path)] = record }
        if bad {
            record.good = 0
            // Said once: a second report of the same run changes nothing.
            guard record.demoted == nil else { return false }
            record.demoted = now
            return true
        }
        record.good += 1
        return false
    }

    /// "Try Turbo again".
    mutating func forgive(_ path: String) { games[Self.key(path)]?.demoted = nil }
    func demoted(_ path: String) -> Bool { games[Self.key(path)]?.demoted != nil }
    var demotedPaths: [String] { games.filter { $0.value.demoted != nil }.keys.sorted() }

    /// The stored text, or an empty guard when it cannot be read.
    static func read(_ data: Data?) -> LVGuard { data.flatMap { try? JSONDecoder().decode(LVGuard.self, from: $0) } ?? LVGuard() }
    var data: Data? { try? JSONEncoder().encode(self) }
}

/// Puts a launch's lines together for MadeiraConfig.applyGame, where the last line of a key wins.
enum LVLaunchText {
    /// - own: the entry's own text (LibraryEntry.gameConfigText).
    /// - global: madeira.cfg. - file: the game's own settings file (GameProfile).
    static func join(engine: LVEngine, own: String?, global: [String: String], file: [String: String]) -> String? {
        let taken = Set(MadeiraConfig.parse(own ?? "").keys).union(global.keys).union(file.keys)
        let lines = engine.lines(without: taken)
        guard !lines.isEmpty else { return own }
        return (lines + (own.map { [$0] } ?? [])).joined(separator: "\n")
    }
}
