//
//  SearchText.swift
//  Go Transit-Tracker
//
//  Forgiving text matching for station / stop / route search: case, accents and
//  punctuation are ignored, so "st catharines" and "saint catharines" both find
//  "St. Catharines".
//

import Foundation

nonisolated enum SearchText {
    /// Spelled-out words riders type that station names abbreviate.
    private static let wordAliases: [String: String] = [
        "saint": "st",
        "mount": "mt",
        "highway": "hwy",
    ]

    /// Lowercased, accent-folded words with punctuation removed, joined by single spaces.
    static func normalized(_ text: String) -> String {
        words(text).joined(separator: " ")
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: " and ")
            // Apostrophes join rather than split, so "oneill" still finds "O'Neill".
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { word in
                let word = String(word)
                return wordAliases[word] ?? word
            }
    }

    /// `text` contains `query` once both are normalized. Empty queries match everything.
    static func matches(_ text: String, query: String) -> Bool {
        let query = normalized(query)
        return query.isEmpty || normalized(text).contains(query)
    }
}
