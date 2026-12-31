// Host tests for frameforge's pure logic. Run: tests/run.sh
import Foundation

var failures = 0, checks = 0
func expect(_ ok: @autoclosure () -> Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok() { failures += 1; print("FAIL line \(line): \(what)") }
}

// MARK: chip
expect(FFChip.detect(gpu: "Apple M2 GPU", model: "iPad14,5") == .m(2), "Metal names the chip")
expect(FFChip.detect(gpu: "Apple M10 GPU", model: "iPad99,1") == .m(10), "a chip newer than the table")
expect(FFChip.detect(gpu: "Apple A17 Pro GPU", model: "iPad16,1") == .other("Apple A17 Pro"), "iPad mini is no M chip")
expect(FFChip.detect(gpu: nil, model: "iPad14,8") == .m(2), "iPad Air M2 by model")
expect(FFChip.detect(gpu: "Something", model: "iPad16,3") == .m(4), "falls back to the model")
expect(FFChip.detect(gpu: nil, model: "iPad15,7") == .other("iPad15,7"), "iPad A16 shares the M3 Air's major number")
expect(FFChip.detect(gpu: "Mali-G78", model: "") == .other("Unknown"), "M in another name is not a chip")

// MARK: plans
func device(_ gen: Int, gb: Int = 8, hz: Int = 120, _ w: Int = 2388, _ h: Int = 1668) -> FFDevice {
    FFDevice(chip: gen == 0 ? .other("x") : .m(gen), memoryGB: gb, maxHz: hz, width: w, height: h)
}
expect(!device(1).supported && device(2).supported && device(5).supported, "M2 and later")
let screens = [(2388, 1668), (2420, 1668), (2732, 2048), (2752, 2064), (2360, 1640), (2266, 1488)]
for (w, h) in screens { for gen in 0...6 { for gb in [6, 8, 12, 16] { for hz in [60, 120] {
    let d = device(gen, gb: gb, hz: hz, w, h)
    let plans = FFMode.allCases.map { FFPlanner.plan($0, on: d) }
    for (mode, p) in zip(FFMode.allCases, plans) {
        expect(p.width % 8 == 0 && p.height % 8 == 0, "multiples of 8")
        expect((320...4096).contains(p.width) && (240...4096).contains(p.height), "a size Madeira's validate() takes")
        expect(abs(Double(p.width) / Double(p.height) / (Double(w) / Double(h)) - 1) < 0.015, "fills the screen (ResolutionChoices.fills)")
        expect(Double(p.outputWidth) <= Double(w) * 1.02 && Double(p.outputHeight) <= Double(h) * 1.02, "MetalFX never past the panel")
        expect([nil, 1.5, 2].contains(p.metalFX), "a factor Madeira offers")
        expect([1, 3, 4].contains(p.fpsMode), "a frame rate Madeira offers")
        expect(p.fpsMode != 4 || hz >= 120, "40 only on 120 Hz")
        expect(FFPlanner.mode(resolution: p.resolution, metalFX: p.metalFX, fpsMode: p.fpsMode, on: d) == mode,
               "a mode is recognised from its own settings: \(mode) M\(gen) \(gb)GB \(hz)Hz \(w)x\(h)")
    }
    let area = { (p: FFPlan) in p.width * p.height }
    expect(area(plans[0]) <= area(plans[1]) && area(plans[1]) <= area(plans[2]), "smooth <= balanced <= quality")
}}}}
expect(FFPlanner.mode(resolution: "1024x768", metalFX: nil, fpsMode: 1, on: device(2)) == nil, "the player's own mix")
expect(FFPlanner.plan(.quality, on: device(2)).fps == 40 && FFPlanner.plan(.quality, on: device(4, gb: 16)).fps == 60, "quality frame rate")
expect(FFPlanner.plan(.quality, on: device(4, gb: 8)).width < FFPlanner.plan(.quality, on: device(4, gb: 16)).width, "8 GB draws less")
expect(FFPlanner.shape(width: 0, height: 0, pixels: 1) == (1280, 720), "no screen yet")
expect(FFPlanner.shape(width: 1668, height: 2388, pixels: 921_600) == FFPlanner.shape(width: 2388, height: 1668, pixels: 921_600), "portrait is turned")

// MARK: engine lines, read back by Madeira's own parser
expect(FFEngine.original.lines.isEmpty, "original adds nothing")
expect(FFEngine.stable.lines(without: []) == ["env.MADEIRA_ECO_NATIVE = 1"], "stable")
let turbo = MadeiraConfig.parse(FFEngine.turbo.lines(without: []).joined(separator: "\n"))
expect(turbo.count == 5 && turbo.values.allSatisfy { $0 == "1" }, "turbo parses as config")
expect(!FFEngine.turbo.lines(without: ["env.MADEIRA_CS_X64"]).contains { $0.contains("FAST_LOCKS") }, "never both kinds of fast lock")
let own = "metalfx-upscale = 2\nenv.MADEIRA_FEX_FAST_LOCKS = 0"
let merged = FFLaunchText.join(engine: .turbo, own: own, global: ["env.MADEIRA_ECO_NATIVE": "0"], file: ["env.MADEIRA_SENDPORT_CACHE": "0"])
let pairs = MadeiraConfig.parse(merged ?? "")
expect(pairs["env.MADEIRA_FEX_FAST_LOCKS"] == "0", "the game's own line wins")
expect(pairs["env.MADEIRA_ECO_NATIVE"] == nil, "madeira.cfg's line is not covered")
expect(pairs["env.MADEIRA_SENDPORT_CACHE"] == nil, "the game file's line is not covered")
expect(pairs["metalfx-upscale"] == "2" && pairs["env.MADEIRA_FEX_APPLE_FEATURES"] == "1", "the rest is kept")
expect(FFLaunchText.join(engine: .original, own: nil, global: [:], file: [:]) == nil, "nothing stays nothing")
expect(FFLaunchText.join(engine: .original, own: own, global: [:], file: [:]) == own, "original leaves the text alone")

// MARK: guard
let path = "C:\\Games\\A.exe"
var g = FFGuard()
expect(g.engine(for: path, wanted: .turbo) == .turbo, "a new game gets Turbo")
expect(!g.ended(path, bad: true), "a run frameforge did not start")
g.launched(path, with: .stable)
expect(!g.ended(path, bad: true) && !g.demoted(path), "a crash on Stable is not Turbo's")
g.launched(path, with: .turbo)
expect(!g.ended(path, bad: false) && g.games[FFGuard.key(path)]?.good == 1, "a good run")
expect(g.ended("c:\\games\\a.EXE", bad: true) && g.demoted(path), "a crash takes Turbo away, any case")
expect(!g.ended(path, bad: true), "said once")
expect(g.engine(for: path, wanted: .turbo) == .stable && g.engine(for: path, wanted: .original) == .original, "then Stable")
expect(FFGuard.read(g.data) == g, "survives a restart")
expect(FFGuard.read(Data("x".utf8)) == FFGuard() && FFGuard.read(nil) == FFGuard(), "a broken file is an empty guard")
g.forgive(path)
expect(g.engine(for: path, wanted: .turbo) == .turbo && g.demotedPaths.isEmpty, "try again")

// MARK: library
let day = Date(timeIntervalSince1970: 1_000_000)
let cards = [
    FFCard(id: "steam:1", title: "Baldur’s Gate® 3", steamID: 1, installed: true, played: day, minutes: 90, bytes: 5),
    FFCard(id: "steam:2", title: "Pokémon-like", steamID: 2, installed: false, played: nil, minutes: 0, bytes: 9),
    FFCard(id: "entry:3", title: "黑神話：悟空", steamID: nil, installed: true, played: day.addingTimeInterval(9), minutes: 10),
    FFCard(id: "steam:4", title: "Age 10", steamID: 4, installed: false), FFCard(id: "steam:5", title: "Age 2", steamID: 5, installed: false),
]
func ids(_ f: FFFilter = .all, _ s: FFSort = .name, _ q: String = "", _ fav: Set<String> = []) -> [String] {
    FFLibrary.query(cards, filter: f, sort: s, search: q, favorites: fav).map(\.id)
}
expect(ids(.all, .name, "baldurs gate 3") == ["steam:1"], "apostrophe and trademark")
expect(ids(.all, .name, "POKEMON") == ["steam:2"], "accents")
expect(ids(.all, .name, "gate bald") == ["steam:1"], "words in any order")
expect(ids(.all, .name, "悟空") == ["entry:3"], "Chinese")
expect(ids(.all, .name, "ＡＧＥ") == ["steam:5", "steam:4"], "full width; 2 before 10")
expect(ids(.all, .name, "  ").count == 5 && ids(.all, .name, "zzz").isEmpty, "blank and no match")
expect(ids(.installed, .recent) == ["entry:3", "steam:1"] && Set(ids(.notInstalled)) == ["steam:2", "steam:4", "steam:5"], "filters")
expect(ids(.favorites, .name, "", ["steam:4"]) == ["steam:4"], "favorites")
expect(ids(.all, .recent).prefix(2) == ["entry:3", "steam:1"], "recent")
expect(ids(.all, .playtime).first == "steam:1" && ids(.all, .size).first == "steam:2", "playtime and size")
expect(FFLibrary.merge(installed: [cards[0]], owned: [FFCard(id: "steam:1", title: "x", steamID: 1, installed: false), cards[1]]).map(\.installed) == [true, false], "installed wins")
expect(FFLibrary.columns(width: 1000, cover: 150, spacing: 20) == 6 && FFLibrary.columns(width: 100, cover: 150, spacing: 20) == 2, "columns")

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
