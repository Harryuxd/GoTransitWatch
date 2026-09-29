//
//  PlatformPatternsStore.swift
//  Go Transit-Tracker
//
//  Shared platform pattern keys + prediction (app Routes, widgets, Union).
//

import Foundation

enum PlatformPatternsStore {
    static let maxEntries = 1200

    static func platformPatternKey(
        fromStop: String,
        toStop: String?,
        tripNumber: String?,
        lineCode: String?,
        departDate: Date
    ) -> String {
        let weekday = Calendar.current.component(.weekday, from: departDate)
        let components = Calendar.current.dateComponents([.hour, .minute], from: departDate)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        return [
            GOStation.scheduleStopCode(for: fromStop),
            toStop.map { GOStation.scheduleStopCode(for: $0) } ?? "*",
            normalizedLineCode(lineCode),
            tripNumber ?? "-",
            String(weekday),
            String(minuteOfDay),
        ].joined(separator: "|")
    }

    static func normalizedLineCode(_ code: String?) -> String {
        switch code?.uppercased() {
        case "GT": return "KI"
        default: return code ?? ""
        }
    }

    static func loadPatterns() -> [String: PlatformPattern] {
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.platformPatternsKey),
              let decoded = try? JSONDecoder().decode([String: PlatformPattern].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func savePatterns(_ patterns: [String: PlatformPattern]) {
        guard let data = try? JSONEncoder().encode(patterns) else { return }
        SharedDefaults.userDefaults().set(data, forKey: SharedDefaults.platformPatternsKey)
    }

    static func prediction(
        from patterns: [String: PlatformPattern],
        fromStop: String,
        toStop: String?,
        tripNumber: String?,
        lineCode: String?,
        departDate: Date
    ) -> PlatformPrediction? {
        let routeKey = platformPatternKey(
            fromStop: fromStop,
            toStop: toStop,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        if let pred = predictionFromPattern(patterns[routeKey]) {
            return pred
        }
        let genericKey = platformPatternKey(
            fromStop: fromStop,
            toStop: nil,
            tripNumber: tripNumber,
            lineCode: lineCode,
            departDate: departDate
        )
        return predictionFromPattern(patterns[genericKey])
    }

    static func predictionFromPattern(_ pattern: PlatformPattern?) -> PlatformPrediction? {
        guard let pattern, pattern.total >= 3 else { return nil }
        guard let top = pattern.counts.max(by: { $0.value < $1.value }) else { return nil }

        let confidence = Double(top.value) / Double(pattern.total)
        guard confidence >= 0.75 else { return nil }

        return PlatformPrediction(
            platform: top.key,
            confidence: confidence,
            sampleSize: pattern.total
        )
    }

    static func updatePattern(
        in patterns: inout [String: PlatformPattern],
        key: String,
        platform: String
    ) {
        var pattern = patterns[key] ?? PlatformPattern(total: 0, counts: [:], updatedAt: Date())
        pattern.total += 1
        pattern.counts[platform, default: 0] += 1
        pattern.updatedAt = Date()
        patterns[key] = pattern
    }

    static func trimIfNeeded(patterns: inout [String: PlatformPattern], max: Int = maxEntries) {
        guard patterns.count > max else { return }
        let sortedKeys = patterns
            .sorted { $0.value.updatedAt > $1.value.updatedAt }
            .prefix(max)
            .map(\.key)
        patterns = Dictionary(uniqueKeysWithValues: sortedKeys.compactMap { key in
            guard let value = patterns[key] else { return nil }
            return (key, value)
        })
    }
}
