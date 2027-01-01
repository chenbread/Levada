// Stand-ins for the parts of Madeira the shell uses, with made-up games and drawn art, so tests/preview/run.sh
// can show the real LVShell in an iPad simulator, where Madeira itself (JIT, Wine) cannot run. Never in the app.
import Combine
import SwiftUI
import UIKit

func L(_ text: String) -> String { Bundle.main.localizedString(forKey: text, value: text, table: "Localizable") }
let scene = ProcessInfo.processInfo.environment["LV_SCENE"] ?? "home"

enum DeviceDiagnostics { static func machine() -> String { "iPad14,5" } }
enum ProMotionIntent { static let panelMaxFPS = 120 }
enum ResolutionChoices {
    static let screen = (pixels: CGSize(width: 2388, height: 1668), ())
    static func resolve(_ value: String) -> String { value }
}
final class LogStore { static let shared = LogStore(); func log(_ text: String) { print(text) } }
struct GameProfile { let windowsPath: String; var text: String { "" } }

enum VideoFrames {
    static var enabled: Bool { true }
    static func shown(_ own: Int?) -> Int { own ?? 0 }
    static func kept(_ choice: Int) -> Int? { choice > 0 ? choice : nil }
}
enum LosslessScaling {
    static var enabled: Bool { true }
    static func shown(_ own: Int?) -> Int? { own }
    static func kept(_ choice: Int?) -> Int? { choice }
}
@MainActor final class LosslessSetupModel: ObservableObject {
    static let shared = LosslessSetupModel()
    struct Setup { var usable = true }
    @Published var setup = Setup()
    func refresh() {}
}
enum LibraryPrefs {
    static func nvidia(_ windowsPath: String) -> Bool { false }
    static func setNvidia(_ on: Bool, for windowsPath: String) {}
}

struct ControlPreset: Identifiable { var id: String, name: String }
enum ControlPresetLayout { static let xboxID = "builtin.xbox", wasdID = "builtin.wasd" }
struct ControlPresetStore {
    var user: [ControlPreset] = []
    static func isBuiltIn(_ id: String) -> Bool { id.hasPrefix("builtin.") }
    static func layout(of p: ControlPreset, screen: Int) -> [Int] { [] }
    static func zones(of p: ControlPreset) -> [Int] { [] }
    func preset(_ id: String) -> ControlPreset? { nil }
    func resolvedID(_ id: String?) -> String? { id }
}
final class ControlPresetsModel: ObservableObject {
    static let shared = ControlPresetsModel(), managerEnabled = true
    static func currentScreen() -> Int { 0 }
    let store = ControlPresetStore(), readOnly = false
    let available = [ControlPreset(id: "builtin.xbox", name: "Xbox controller"), ControlPreset(id: "builtin.wasd", name: "Keyboard")]
    @discardableResult func copyQuietly(_ id: String) -> String? { nil }
    func keepQuietly(controls: [Int], zones: [Int]) -> Bool { false }
}
enum OfflineLayoutEdit { static func start(_ id: String) {} }
struct LibraryEntry: Identifiable {
    var id = UUID()
    var title: String
    var steamAppID: Int?
    var steamID: Int? { nil }
    var coverFile: String?
    var desktop: Bool?, bigPicture: Bool?
    var resolution = "1144x800", metalFXUpscale: Double? = 2, fpsMode = 1
    var frameGeneration: Bool?, videoFrames: Int?, losslessScaling: Int?
    var touchControls = true, controlLayout: String? = "builtin.xbox", controls: [Int]?, zones: [Int]?
    var windowsPath: String { "C:\\Games\\\(title).exe" }
    var gameConfigText: String? { nil }
    var runsOnWineLinux: Bool { false }
    static func bigPictureTarget(in entries: [LibraryEntry]) -> LibraryEntry { LibraryEntry(title: "Steam") }
}
final class LibraryModel: ObservableObject {
    static let shared = LibraryModel()
    var entries: [LibraryEntry] = []
    func save(_ entry: LibraryEntry) { entries.removeAll { $0.id == entry.id }; entries.append(entry) }
}
struct LibraryReadyGame: Identifiable {
    let id: String, entry: LibraryEntry, played: Date?
    var note: String { "Steam · " + (played == nil ? L("Not played yet") : L("Played yesterday")) }
}
@MainActor final class NewLookGames: ObservableObject {
    static let shared = NewLookGames()
    @Published private(set) var all: [LibraryReadyGame] = scene == "empty" ? [] :
        ["Starfall Harbor", "Iron Meridian", "Paper Kingdoms", "Night Courier", "The Long Orchard", "Voidrunner 2", "Clockwork Tide", "霧隱山城"]
            .enumerated().map { i, title in
                LibraryReadyGame(id: "steam:\(i + 1)", entry: LibraryEntry(title: title, steamAppID: i + 1), played: i < 6 ? Date(timeIntervalSinceNow: -Double(i + 1) * 90_000) : nil)
            }
}
enum NewLookLibraryPage { static func load() {} }
struct SteamOwnedGame { let id: Int, name: String, installBytes: UInt64? }
struct SteamPlaytime: Equatable { var minutes: Int, lastPlayed: Int }
@MainActor final class SteamOwnedLibrary: ObservableObject {
    static let shared = SteamOwnedLibrary()
    static let enabled = true
    enum State { case queued, active, paused, failed(String) }
    struct Progress { var fraction = 0.42 }
    struct Download { var state: State; var progress = Progress() }
    @Published var signedIn = scene != "empty"
    @Published var otherGames: [SteamOwnedGame] = []
    @Published var owned: [SteamOwnedGame] = scene == "empty" ? [] :
        (["Ashen Vale", "Bridge & Bramble", "Cobalt Skies", "Dune Ledger", "Echoes of the Extremely Long Subtitle: Definitive Edition", "Frostline", "Glass Garden", "Hollow Signal", "Inkbound Isles", "Jade Circuit"]
            .enumerated().map { SteamOwnedGame(id: 100 + $0, name: $1, installBytes: UInt64($0 + 1) << 30) })
    @Published var playtime: [Int: SteamPlaytime] = [1: .init(minutes: 1275, lastPlayed: 0), 100: .init(minutes: 90, lastPlayed: 0), 101: .init(minutes: 80, lastPlayed: 0), 102: .init(minutes: 70, lastPlayed: 0)]
    @Published var downloads: [Int: Download] = [100: .init(state: .active), 101: .init(state: .queued), 102: .init(state: .paused)]
    var listed: [SteamOwnedGame] { owned }
    func game(_ id: Int) -> SteamOwnedGame? { owned.first { $0.id == id } }
    func addFreeGame(_ text: String) async -> String { text }
}
enum SteamSignIn { static let accountName: String? = "player_one" }
struct SteamSignInView: View { var body: some View { Text("sign in") } }
struct SteamGameSheet: View { let appID: Int; let open: (LibraryEntry) -> Void; var body: some View { Text("\(appID)") } }
enum NewLookTab { case library, stores, downloads, settings, search }
@MainActor final class NewLookDownloads: ObservableObject { static let shared = NewLookDownloads(); @Published var badge: String? = scene == "empty" ? nil : "42%" }
struct NewLookStatusPill: View {
    let enableJIT: () -> Void
    var body: some View {
        Label("JIT", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).frame(minHeight: 32).background(Color(uiColor: .tertiarySystemFill), in: Capsule())
    }
}
@MainActor final class LibraryPins: ObservableObject {
    static let shared = LibraryPins()
    @Published var ids = scene == "empty" ? [] : ["steam:3", "steam:5", "steam:106"]
    func pinned(_ id: String) -> Bool { ids.contains(id) }
    func toggle(_ id: String) { if pinned(id) { ids.removeAll { $0 == id } } else { ids.append(id) } }
}

// Art: a gradient from the game's number.
enum LibraryCoverCache {
    struct Source: Hashable {
        let key: Int
        static func hero(_ e: LibraryEntry) -> Source? { e.steamAppID.map { Source(key: $0) } }
        static func entry(_ e: LibraryEntry) -> Source? { hero(e) }
        static func steam(_ id: Int) -> Source { Source(key: id) }
    }
}
struct DrawnArt: View {
    let key: Int
    var body: some View {
        let hue = Double(key * 47 % 100) / 100
        LinearGradient(colors: [Color(hue: hue, saturation: 0.7, brightness: 0.85), Color(hue: (hue + 0.15).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.3)],
                       startPoint: .topTrailing, endPoint: .bottomLeading)
    }
}
struct LibraryHomeArt<P: View>: View { let source: LibraryCoverCache.Source?; @ViewBuilder var placeholder: () -> P; var body: some View { DrawnArt(key: source?.key ?? 0) } }
struct LibraryHomeBlur: View { let entry: LibraryEntry; var body: some View { DrawnArt(key: entry.steamAppID ?? 0) } }
struct LibraryHomeLogo: View {
    let entry: LibraryEntry; let size: CGSize
    var body: some View { Text(entry.title).font(.largeTitle.bold()).lineLimit(2).frame(width: size.width, height: size.height, alignment: .bottomLeading) }
}
struct LibraryArtwork: View { let entry: LibraryEntry; var body: some View { DrawnArt(key: entry.steamAppID ?? 0) } }
struct LibraryCachedArtwork: View { let source: LibraryCoverCache.Source?; var glyph: String?; var body: some View { DrawnArt(key: source?.key ?? 0) } }
struct LibraryHomePanel<S: InsettableShape>: ViewModifier {
    let shape: S
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular, in: shape) } else { content.background(.ultraThinMaterial, in: shape) }
    }
}
struct LibraryHomeRound: View {
    let id: String, symbol: String, label: String, action: () -> Void
    var body: some View { Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).modifier(LibraryHomePanel(shape: Circle())) }.buttonStyle(.plain) }
}
struct LibraryHomePill: View {
    let id: String, title: String; var symbol: String?; let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { if let symbol { Image(systemName: symbol) }; Text(title).lineLimit(1).minimumScaleFactor(0.8) }
                .fontWeight(.semibold).padding(.horizontal, 20).frame(minHeight: 50).modifier(LibraryHomePanel(shape: Capsule()))
        }.buttonStyle(.plain)
    }
}

// The controller's highlight: nothing to show without one.
@MainActor final class PadHighlight: ObservableObject {
    static let shared = PadHighlight(); static let enabled = false; static let animation: Animation? = nil
    @Published var focus: String?; @Published var shown = false; var page = "library"
    let scrollRequest = PassthroughSubject<String, Never>()
    func move(to id: String?, scroll: Bool = true) {}
    func setGrid(_ id: String, ids: [String], columns: Int) {}
    func removeGrid(_ id: String) {}
}
func padNext<T: Equatable>(_ values: [T], after current: T) -> T { values[((values.firstIndex(of: current) ?? -1) + 1) % values.count] }
extension View {
    func padItem(_ id: String, cornerRadius: CGFloat = 16, grid: String? = nil, play: (() -> Void)? = nil, menu: (() -> Void)? = nil,
                 alt: (() -> Void)? = nil, capsule: Bool = false, press: @escaping () -> Void) -> some View { self }
    func padRow(_ id: String, press: @escaping () -> Void) -> some View { self }
    func padPicker<T: Equatable>(_ id: String, _ selection: Binding<T>, _ values: [T]) -> some View { self }
    func padSheet() -> some View { self }
}
private struct InsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues { var newLookHintsInset: CGFloat { get { self[InsetKey.self] } set { self[InsetKey.self] = newValue } } }

@main struct PreviewApp: App {
    init() { if scene == "library" { LVShellModel.shared.page = .library } }
    var body: some Scene {
        WindowGroup {
            if scene == "performance" { LVPerformanceView() } else {
                TabView { NavigationStack { LVShell(enableJIT: {}, open: { _ in }, play: { _ in }, refresh: nil) }.tabItem { Text("Library") } }
            }
        }
    }
}
