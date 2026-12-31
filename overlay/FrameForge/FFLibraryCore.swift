//  frameforge: a Big Picture shell and performance profiles for Madeira.
//  Copyright (C) 2026 frameforge contributors. Based on Madeira, Copyright (C) Will Faust and contributors.
//  SPDX-License-Identifier: GPL-3.0-or-later (with the Madeira Converter Exception, see LICENSE-EXCEPTION.md)

//  FFLibraryCore: the library's filter, sort and search, and the home shelves. Foundation only,
//  so tests/ compiles and runs it on Linux.

import Foundation

/// One game of the library: installed (from any store) or owned on Steam and not installed.
struct FFCard: Identifiable, Equatable {
    /// "steam:<app id>" for a Steam game, the same id Madeira's own library and pins use.
    let id: String
    var title: String
    var steamID: Int?
    var installed: Bool
    var played: Date?
    /// Steam's playtime.
    var minutes = 0
    var bytes: UInt64?
}

enum FFFilter: String, CaseIterable, Identifiable {
    case all, installed, notInstalled, favorites
    var id: String { rawValue }
}

enum FFSort: String, CaseIterable, Identifiable {
    case recent, name, playtime, size
    var id: String { rawValue }
}

enum FFLibrary {
    /// Installed games first by the caller, then the account's other games: one card a game.
    static func merge(installed: [FFCard], owned: [FFCard]) -> [FFCard] {
        var seen = Set<String>()
        return (installed + owned).filter { seen.insert($0.id).inserted }
    }

    static func query(_ cards: [FFCard], filter: FFFilter, sort: FFSort, search: String, favorites: Set<String>) -> [FFCard] {
        let words = fold(search).split(separator: " ").map(String.init)
        let kept = cards.filter { card in
            switch filter {
            case .all: break
            case .installed: if !card.installed { return false }
            case .notInstalled: if card.installed { return false }
            case .favorites: if !favorites.contains(card.id) { return false }
            }
            guard !words.isEmpty else { return true }
            let title = fold(card.title)
            return words.allSatisfy { title.contains($0) }
        }
        return kept.sorted { a, b in
            switch sort {
            case .recent:
                // Played games by date, then installed ones, then the rest; names settle a tie.
                if a.played != b.played { return (a.played ?? .distantPast) > (b.played ?? .distantPast) }
                if a.installed != b.installed { return a.installed }
            case .playtime: if a.minutes != b.minutes { return a.minutes > b.minutes }
            case .size: if a.bytes != b.bytes { return (a.bytes ?? 0) > (b.bytes ?? 0) }
            case .name: break
            }
            return byName(a, b)
        }
    }

    static func byName(_ a: FFCard, _ b: FFCard) -> Bool {
        let order = a.title.localizedStandardCompare(b.title)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }

    /// Lower case, no accents, full-width letters as half-width, trademark signs and punctuation as spaces.
    static func fold(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let letters = plain.unicodeScalars.map { scalar -> Character in
            // An apostrophe joins ("Baldur's" is found by "baldurs").
            if scalar == "'" || scalar == "\u{2019}" { return "\u{0}" }
            return CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(letters.filter { $0 != "\u{0}" }).split(separator: " ").joined(separator: " ")
    }

    /// How many covers fit across, at least two.
    static func columns(width: Double, cover: Double, spacing: Double) -> Int {
        max(2, Int((width + spacing) / (cover + spacing)))
    }
}
