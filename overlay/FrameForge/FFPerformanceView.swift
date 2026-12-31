//  frameforge: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 frameforge contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  FFPerformanceView: what this iPad is, what each mode means on it, and the engine switches.

import SwiftUI

struct FFPerformanceView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FFSettings.engineKey) private var engine = FFEngine.stable.rawValue
    @State private var asking: FFMode?
    @State private var held: [String] = []
    @State private var thermal = ProcessInfo.processInfo.thermalState
    @ObservedObject private var games = NewLookGames.shared

    private var tunable: [LibraryEntry] { games.all.map(\.entry).filter { FFProfiles.available(for: $0) } }

    var body: some View {
        let device = FFDevice.current
        NavigationStack {
            Form {
                Section(L("This iPad")) {
                    LabeledContent(L("Chip"), value: device.chip.name)
                    LabeledContent(L("Memory"), value: "\(device.memoryGB) GB")
                    LabeledContent(L("Display"), value: "\(device.width) × \(device.height) · \(device.maxHz) Hz")
                    LabeledContent(L("Temperature"), value: heat)
                    if !device.supported {
                        Label(L("frameforge is tuned for M2 and later. Games may run slowly here."), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    ForEach(FFMode.allCases) { mode in
                        Button { asking = mode } label: {
                            HStack {
                                Label(mode.title, systemImage: mode.symbol)
                                Spacer()
                                Text(verbatim: FFPlanner.plan(mode, on: device).summary).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(tunable.isEmpty)
                        .padRow("ff-mode-" + mode.rawValue) { asking = mode }
                    }
                } header: { Text(L("Set every installed game to")) } footer: {
                    Text(L("Each game also has its own mode, beside Play. These are starting points for this chip, not measurements: if a game is slow, pick Smooth."))
                }
                Section {
                    Picker(L("Engine"), selection: $engine) {
                        ForEach(FFEngine.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                    .padPicker("ff-engine", $engine, FFEngine.allCases.map(\.rawValue))
                } header: { Text(L("Engine")) } footer: {
                    Text(L("Stable keeps housekeeping threads off the fast cores. Turbo also turns on Madeira's experimental speed switches; a game that stops by itself with Turbo goes back to Stable. Applies from the next launch."))
                }
                if !held.isEmpty {
                    Section(L("Held on Stable")) {
                        ForEach(held, id: \.self) { path in
                            HStack {
                                Text(verbatim: title(path)).lineLimit(1)
                                Spacer()
                                Button(L("Try Turbo again")) { FFLaunch.forgive(path); read() }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L("Performance"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: read)
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: RunLoop.main)) { _ in
            thermal = ProcessInfo.processInfo.thermalState
        }
        .alert(String(format: L("Set %lld games to %@?"), tunable.count, asking?.title ?? ""),
               isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { mode in
            Button(L("Set")) { for entry in tunable { FFProfiles.apply(mode, to: entry) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L("This replaces each game's resolution, MetalFX and FPS limit."))
        }
    }

    private func read() { held = FFLaunch.guardState.demotedPaths }
    private func title(_ path: String) -> String {
        games.all.first { FFGuard.key($0.entry.windowsPath) == path }?.entry.title ?? path
    }
    private var heat: String {
        switch thermal {
        case .nominal: return L("Normal")
        case .fair: return L("Warm")
        case .serious: return L("Hot")
        case .critical: return L("Too hot")
        @unknown default: return "?"
        }
    }
}
