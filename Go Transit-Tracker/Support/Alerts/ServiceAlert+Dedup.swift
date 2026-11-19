//
//  ServiceAlert+Dedup.swift
//  Go Transit-Tracker
//
//  Metrolinx often posts one notice several times: once for the train line,
//  once for the replacement bus routes, once as a station information alert
//  (e.g. "Dec. 4-5: Service adjustments" as M…640 / M…641 / M…642). Each copy
//  has its own code but the same title and text, so a trip touching all three
//  listed the notice three times. Copies are merged into one alert that keeps
//  every line, stop and trip, so matching still finds it everywhere.
//

import Foundation

extension ServiceAlert {
    /// Same notice if the title and body match once markup, spacing and punctuation are ignored.
    /// Different stations' "Elevator out of service" alerts have different bodies, so they stay apart.
    var duplicateKey: String? {
        let title = Self.dedupNormalized(subjectEnglish ?? alertTitle)
        let body = Self.dedupNormalized(bodyEnglish ?? alertDescription)
        guard !title.isEmpty, !body.isEmpty else { return nil }
        return title + "|" + body
    }

    private static func dedupNormalized(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        let withoutTags = value.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return String(withoutTags.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Merges duplicate notices across both feeds. A notice posted in the service feed
    /// stays a service alert even if an information copy exists. Order is preserved.
    static func mergingDuplicates(service: [ServiceAlert], info: [ServiceAlert]) -> (service: [ServiceAlert], info: [ServiceAlert]) {
        var groups: [String: [ServiceAlert]] = [:]
        for alert in service + info {
            if let key = alert.duplicateKey { groups[key, default: []].append(alert) }
        }
        var emitted = Set<String>()
        func collapse(_ alerts: [ServiceAlert]) -> [ServiceAlert] {
            alerts.compactMap { alert in
                guard let key = alert.duplicateKey, let copies = groups[key], copies.count > 1 else { return alert }
                guard emitted.insert(key).inserted else { return nil }
                return merged(copies)
            }
        }
        // Service first, so a notice in both feeds lands in the service list.
        let mergedService = collapse(service)
        let mergedInfo = collapse(info)
        return (mergedService, mergedInfo)
    }

    /// The first copy (service feed order) supplies the text and code; scope is the union of all copies.
    private static func merged(_ copies: [ServiceAlert]) -> ServiceAlert {
        let base = copies[0]
        func union<T: Hashable>(_ items: [[T]?]) -> [T]? {
            var seen = Set<T>(), out: [T] = []
            for item in items.compactMap({ $0 }).joined() where seen.insert(item).inserted { out.append(item) }
            return out.isEmpty ? nil : out
        }
        let affected = union(copies.map { $0.affectedLines?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } })
        let posted = copies.compactMap(\.postedDateTime).max()
        return ServiceAlert(
            code: base.code,
            parentCode: base.parentCode,
            status: base.status,
            postedDateTime: posted ?? base.postedDateTime,
            subjectEnglish: base.subjectEnglish,
            bodyEnglish: base.bodyEnglish,
            category: base.category,
            subCategory: base.subCategory,
            lines: union(copies.map(\.lines)),
            stops: union(copies.map(\.stops)),
            trips: union(copies.map(\.trips)),
            alertTitle: base.alertTitle,
            alertDescription: base.alertDescription,
            affectedLines: affected?.joined(separator: ", "),
            startDate: base.startDate,
            endDate: base.endDate,
            alertType: base.alertType
        )
    }
}
