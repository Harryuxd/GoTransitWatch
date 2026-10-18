//
//  GOAssistantTools.swift
//  Go Transit-Tracker
//
//  Deterministic GO Transit lookups for the Ask assistant and App Intents.
//  The LLM never invents schedules, platforms, or amenities — these tools own facts.
//

import Foundation
import CoreLocation

/// Snapshot of rider context the assistant may use when answering.
struct GOAssistantContext: Sendable, Equatable {
    var fromCode: String?
    var toCode: String?
    var nearestCode: String?
    var latitude: Double?
    var longitude: Double?
}

/// Shared fact tools used by Foundation Models, cloud fallback, and App Intents.
@MainActor
enum GOAssistantTools {
    private static let service = GOTransitService.shared

    // MARK: - Nearest station

    static func nearestStation(context: GOAssistantContext) -> String {
        if let code = context.nearestCode,
           let station = GOStation.station(forStopCode: code) {
            return formatStation(station, distanceMeters: nil)
        }
        if let lat = context.latitude, let lon = context.longitude {
            let location = CLLocation(latitude: lat, longitude: lon)
            let station = GOStation.nearest(to: location)
            let meters = station.distance(from: location)
            return formatStation(station, distanceMeters: meters)
        }
        return "Location unavailable. Enable Location Services, or tell me a station name."
    }

    // MARK: - Next trips on a corridor

    static func nextTrips(
        fromCode: String,
        toCode: String,
        limit: Int = 3
    ) async -> String {
        let (dialog, _) = await nextTripsDetailed(fromCode: fromCode, toCode: toCode, limit: limit)
        return dialog
    }

    static func nextTripsDetailed(
        fromCode: String,
        toCode: String,
        limit: Int = 3
    ) async -> (dialog: String, items: [GOAssistantDepartureItem]) {
        let from = GOStation.canonicalStopCode(for: fromCode) ?? fromCode.uppercased()
        let to = GOStation.canonicalStopCode(for: toCode) ?? toCode.uppercased()
        guard let fromStation = GOStation.station(forStopCode: from),
              let toStation = GOStation.station(forStopCode: to) else {
            return ("I couldn't match those station codes. Try names like Union or Brampton.", [])
        }

        do {
            let response = try await service.getNextService(stopCode: from)
            let items = flattenNextService(response.nextService, destinationHint: to)
            if items.isEmpty {
                return ("No upcoming departures found from \(fromStation.contextMenuName) toward \(toStation.contextMenuName) right now.", [])
            }
            let topItems = Array(items.prefix(max(1, min(limit, 5))))
            let phrases = topItems.map { item -> String in
                let onTime = item.status.isEmpty
                    || item.status.caseInsensitiveCompare("On Time") == .orderedSame
                return onTime ? item.time : "\(item.time) (\(item.status.lowercased()))"
            }
            let dialog: String
            if phrases.count == 1 {
                dialog = "The next train from \(fromStation.contextMenuName) to \(toStation.contextMenuName) leaves at \(phrases[0])."
            } else {
                dialog = "Next trains from \(fromStation.contextMenuName) to \(toStation.contextMenuName): "
                    + phrases.joined(separator: ", ") + "."
            }
            return (dialog, topItems)
        } catch {
            return ("Couldn't load live departures: \(error.localizedDescription)", [])
        }
    }

    // MARK: - Station amenities / parking

    static func stationFacilities(stopCode: String) async -> String {
        let code = GOStation.canonicalStopCode(for: stopCode) ?? stopCode.uppercased()
        guard let station = GOStation.station(forStopCode: code) else {
            return "Unknown station code \(stopCode)."
        }

        var parts: [String] = ["\(station.name) (\(station.stopCode))"]

        let chips = GOStopAmenitiesCatalog.mergedAmenityChips(stopCode: code, stationPage: nil)
        if !chips.isEmpty {
            parts.append("Amenities: " + chips.map(\.label).joined(separator: ", "))
        }

        do {
            let page = try await GOStationPageService.shared.fetchStationPage(stopCode: code)
            if !page.parkingLots.isEmpty {
                let lots = page.parkingLots.map { lot -> String in
                    var line = lot.name
                    if let spaces = lot.spotCount {
                        line += " (\(spaces) spaces)"
                    }
                    return line
                }
                parts.append("Parking: " + lots.joined(separator: "; "))
            } else if page.facilityFlags.contains(where: {
                $0.key.lowercased().contains("park") || $0.displayLabel.lowercased().contains("park")
            }) {
                parts.append("Parking: listed in station facilities.")
            } else if chips.isEmpty {
                parts.append("No parking/amenity details in our catalog for this stop yet.")
            }
            if let address = page.info?.address, !address.isEmpty {
                parts.append("Address: \(address)")
            }
        } catch {
            if chips.isEmpty {
                parts.append("Couldn't load gotransit.com station page (\(error.localizedDescription)).")
            }
        }

        return parts.joined(separator: "\n")
    }

    // MARK: - Alerts for a line / station

    static func alertsSummary(lineCode: String? = nil, stopCode: String? = nil) async -> String {
        let (dialog, _) = await alertsDetailed(lineCode: lineCode, stopCode: stopCode)
        return dialog
    }

    static func alertsDetailed(
        lineCode: String? = nil,
        stopCode: String? = nil
    ) async -> (dialog: String, titles: [String]) {
        do {
            let payload = try await ServiceAlertsStore.load(forceRefresh: false)
            var alerts = payload.serviceAlerts + payload.infoAlerts
            if let lineCode {
                let needle = lineCode.uppercased()
                alerts = alerts.filter { alert in
                    (alert.affectedLines ?? "").uppercased().contains(needle)
                        || (alert.lines ?? []).contains(where: { ($0.code ?? "").uppercased() == needle })
                }
            }
            if let stopCode {
                let code = (GOStation.canonicalStopCode(for: stopCode) ?? stopCode).uppercased()
                let name = GOStation.station(forStopCode: code)?.name.lowercased() ?? ""
                alerts = alerts.filter { alert in
                    (alert.stops ?? []).contains(where: {
                        ($0.code ?? "").uppercased() == code
                            || ($0.name ?? "").lowercased().contains(name)
                    })
                        || (alert.alertTitle ?? "").lowercased().contains(name)
                        || (alert.bodyEnglish ?? "").lowercased().contains(name)
                }
            }
            if alerts.isEmpty {
                let targetName = lineCode.flatMap { GOLine.find(code: $0)?.name }
                    ?? stopCode.flatMap { GOStation.station(forStopCode: $0)?.contextMenuName }
                    ?? "GO Transit"
                return ("No active service alerts for \(targetName) right now. Everything is running normally.", [])
            }
            let titles = alerts.prefix(5).map { alert in
                alert.alertTitle ?? alert.subjectEnglish ?? "Service Alert"
            }
            let lines = titles.map { "• \($0)" }
            return (lines.joined(separator: "\n"), titles)
        } catch {
            return ("Couldn't load alerts: \(error.localizedDescription)", [])
        }
    }

    // MARK: - Platform lookup

    static func platformLookup(
        destinationCode: String,
        atStationCode: String = "UN"
    ) async -> (dialog: String, platform: String?, departureTime: String?, lineName: String?) {
        let at = GOStation.canonicalStopCode(for: atStationCode) ?? atStationCode.uppercased()
        let dest = GOStation.canonicalStopCode(for: destinationCode) ?? destinationCode.uppercased()
        guard let atStation = GOStation.station(forStopCode: at),
              let destStation = GOStation.station(forStopCode: dest) else {
            return ("I couldn't identify the station. Please check the station name.", nil, nil, nil)
        }

        do {
            let response = try await service.getNextService(stopCode: at)
            let items = flattenNextService(response.nextService, destinationHint: dest)
            guard let first = items.first else {
                return ("No upcoming departures found toward \(destStation.contextMenuName) from \(atStation.contextMenuName) right now.", nil, nil, nil)
            }
            if let plat = first.platform, !plat.isEmpty, plat != "-" {
                let dialog = "The next \(first.lineName) train to \(destStation.contextMenuName) departs from Platform \(plat) at \(first.time)."
                return (dialog, plat, first.time, first.lineName)
            } else {
                let dialog = "The next train to \(destStation.contextMenuName) departs at \(first.time). Platform has not been posted yet (usually 10 minutes prior to departure)."
                return (dialog, nil, first.time, first.lineName)
            }
        } catch {
            return ("Couldn't check platform: \(error.localizedDescription)", nil, nil, nil)
        }
    }

    // MARK: - UP Express

    static func nextUPExpress(toPearson: Bool) async -> (dialog: String, departureTime: String?, status: String?) {
        let destination = toPearson ? "Pearson Airport" : "Union Station"
        let from = toPearson ? "Union" : "Pearson"
        let vm = UPExpressViewModel()
        vm.fromStation = toPearson ? .union : .pearson
        vm.toStation = toPearson ? .pearson : .union
        await vm.loadBoard()
        if let first = vm.boardTrips.first {
            let formatter = DateFormatter()
            formatter.dateFormat = AppSettings.shared.timeFormat == .twentyFourHour ? "HH:mm" : "h:mm a"
            let time = formatter.string(from: first.predictedDepart)
            let status = first.status.label
            let dialog = "The next UP Express to \(destination) departs \(from) at \(time) (\(status))."
            return (dialog, time, status)
        }
        return ("No upcoming UP Express departures found right now.", nil, nil)
    }

    // MARK: - Line membership

    static func linesServing(stopCode: String) -> String {
        let code = GOStation.canonicalStopCode(for: stopCode) ?? stopCode.uppercased()
        guard let station = GOStation.station(forStopCode: code) else {
            return "Unknown station \(stopCode)."
        }
        let names = station.lines.compactMap { GOLine.find(code: $0)?.name ?? $0 }
        if names.isEmpty {
            return "Line list unavailable for \(station.name)."
        }
        return "\(station.name) is on: " + names.joined(separator: ", ")
    }

    /// Resolve a free-text station name or code to a stop code.
    /// Tolerates missing “GO”, common nicknames, and light typos.
    static func resolveStopCode(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let canonical = GOStation.canonicalStopCode(for: trimmed),
           GOStation.station(forStopCode: canonical) != nil {
            return canonical
        }
        let upper = trimmed.uppercased()
        if upper.count <= 4, let exact = GOStation.station(forStopCode: upper) {
            return exact.stopCode
        }

        let needle = Self.normalizeStationQuery(trimmed)
        guard needle.count >= 2 else { return nil }

        if let alias = stationAliases[needle] {
            return alias
        }

        // Exact match on normalized catalog names (“bramalea” ↔ “Bramalea GO”).
        for station in GOStation.all {
            if Self.normalizeStationQuery(station.name) == needle {
                return station.stopCode
            }
            if Self.normalizeStationQuery(station.contextMenuName) == needle {
                return station.stopCode
            }
        }

        // Prefer the longest station name that contains / is contained by the needle.
        let ranked = GOStation.all.compactMap { station -> (GOStation, Int)? in
            let name = Self.normalizeStationQuery(station.name)
            let short = Self.normalizeStationQuery(station.contextMenuName)
            if name == needle || short == needle { return (station, 1000 + name.count) }
            if needle.count >= 4, name.contains(needle) || short.contains(needle) {
                return (station, 500 + needle.count)
            }
            if name.count >= 4, needle.contains(name) || needle.contains(short) {
                return (station, 400 + name.count)
            }
            // Light typo tolerance for longer names (e.g. Bramalae → Bramalea).
            if needle.count >= 5, Self.editDistance(needle, name) <= 1 {
                return (station, 300)
            }
            if needle.count >= 6, Self.editDistance(needle, short) <= 1 {
                return (station, 300)
            }
            return nil
        }
        .sorted { $0.1 > $1.1 }

        return ranked.first?.0.stopCode
    }

    /// Find every GO station mentioned in free text (longest matches first).
    static func resolveStations(in text: String) -> [(code: String, name: String)] {
        let lower = text.lowercased()
        var found: [(code: String, name: String, rank: Int)] = []
        var claimedRanges: [Range<String.Index>] = []

        let candidates = GOStation.all.flatMap { station -> [(String, GOStation)] in
            let full = Self.normalizeStationQuery(station.name)
            let short = Self.normalizeStationQuery(station.contextMenuName)
            var keys = [full, short]
            // Also try bare name without “innovation district” etc. for Brampton.
            if short.contains(" ") {
                keys.append(short.split(separator: " ").prefix(1).joined())
            }
            return Array(Set(keys.filter { $0.count >= 3 })).map { ($0, station) }
        }
        .sorted { $0.0.count > $1.0.count }

        for (key, station) in candidates {
            guard let range = lower.range(of: key) else { continue }
            if claimedRanges.contains(where: { $0.overlaps(range) }) { continue }
            claimedRanges.append(range)
            found.append((station.stopCode, station.name, key.count))
        }

        // Alias phrases (exhibition place, cne, …).
        for (alias, code) in stationAliases.sorted(by: { $0.key.count > $1.key.count }) {
            guard alias.count >= 3, let range = lower.range(of: alias) else { continue }
            if claimedRanges.contains(where: { $0.overlaps(range) }) { continue }
            guard let station = GOStation.station(forStopCode: code) else { continue }
            claimedRanges.append(range)
            found.append((station.stopCode, station.name, alias.count))
        }

        // Deduplicate by code, keep first (longest).
        var seen = Set<String>()
        var result: [(code: String, name: String)] = []
        for item in found.sorted(by: { $0.rank > $1.rank }) {
            if seen.insert(item.code).inserted {
                result.append((item.code, item.name))
            }
        }
        return result
    }

    /// Parse “from A to B”, “to B from A”, “A to B”, “get to B from A”.
    static func extractRouteEndpoints(from question: String) -> (from: String, to: String)? {
        let lower = question.lowercased()

        if let fromRange = lower.range(of: " from "),
           let toRange = lower.range(of: " to ") {
            if fromRange.lowerBound < toRange.lowerBound {
                // "from A to B"
                let fromPart = String(lower[fromRange.upperBound..<toRange.lowerBound])
                let toPart = String(lower[toRange.upperBound...])
                if let from = resolveStopCode(fromPart) ?? resolveStations(in: fromPart).first?.code,
                   let to = resolveStopCode(toPart) ?? resolveStations(in: toPart).first?.code,
                   from != to {
                    return (from, to)
                }
            } else {
                // "to B from A" / "get to B from A"
                let toPart = String(lower[toRange.upperBound..<fromRange.lowerBound])
                let fromPart = String(lower[fromRange.upperBound...])
                if let to = resolveStopCode(toPart) ?? resolveStations(in: toPart).first?.code,
                   let from = resolveStopCode(fromPart) ?? resolveStations(in: fromPart).first?.code,
                   from != to {
                    return (from, to)
                }
            }
        }

        // Simple "A to B"
        if let toRange = lower.range(of: " to ") {
            let before = String(lower[..<toRange.lowerBound])
            let after = String(lower[toRange.upperBound...])
            if let from = resolveStations(in: before).last?.code,
               let to = resolveStations(in: after).first?.code,
               from != to {
                return (from, to)
            }
        }

        return nil
    }

    // MARK: - Station query helpers

    /// Strip punctuation / “GO” / “Station” so “Exhibition GO” ↔ “exhibition”.
    static func normalizeStationQuery(_ raw: String) -> String {
        var s = raw.lowercased()
        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        s = String(s.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffixes = [" go station", " station go", " go centre", " go center", " station", " go"]
        for suffix in suffixes where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Common rider nicknames → stop codes (never invent outside this map + catalog).
    private static let stationAliases: [String: String] = [
        "exhibition": "EX",
        "exhibition place": "EX",
        "the exhibition": "EX",
        "the cne": "EX",
        "cne": "EX",
        "bramalea": "BE",
        "union": "UN",
        "union station": "UN",
        "brampton": "BR",
        "brampton innovation": "BR",
        "brampton innovation district": "BR",
        "oshawa": "OS",
        "durham college": "OS",
        "durham college oshawa": "OS",
        "hamilton": "HA",
        "hamilton go centre": "HA",
        "st catharines": "SCTH",
        "st. catharines": "SCTH",
        "niagara": "NI",
        "niagara falls": "NI",
        "guelph": "GL",
        "guelph central": "GL",
        "kitchener": "KI",
        "milton": "ML",
        "lisgar": "LS",
    ]

    /// Small Levenshtein distance for typo tolerance.
    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            }
            prev = cur
        }
        return prev[b.count]
    }

    // MARK: - Helpers

    private static func formatStation(_ station: GOStation, distanceMeters: CLLocationDistance?) -> String {
        var line = "\(station.name) (\(station.stopCode))"
        if let distanceMeters {
            if distanceMeters < 1000 {
                line += String(format: " · ~%.0f m away", distanceMeters)
            } else {
                line += String(format: " · ~%.1f km away", distanceMeters / 1000)
            }
        }
        let lines = station.lines.compactMap { GOLine.find(code: $0)?.name ?? $0 }
        if !lines.isEmpty {
            line += "\nLines: " + lines.joined(separator: ", ")
        }
        return line
    }

    static func flattenNextService(
        _ data: NextServiceData?,
        destinationHint: String
    ) -> [GOAssistantDepartureItem] {
        guard let lines = data?.lines else { return [] }
        let hint = destinationHint.uppercased()
        let hintName = GOStation.station(forStopCode: hint)?.name.lowercased() ?? ""
        // Keep schedule order; only fall back to opposite-direction trips when nothing
        // matches the requested destination (avoids showing Kitchener-bound trains for a
        // "toward Union" query).
        var matched: [GOAssistantDepartureItem] = []
        var others: [GOAssistantDepartureItem] = []

        for line in lines {
            let lineCode = line.lineCode ?? "GO"
            let lineName = line.lineName ?? GOLine.find(code: lineCode)?.name ?? lineCode
            for trip in line.extractedTrips.prefix(8) {
                let rawDest = (trip.destinationName ?? trip.destinationCode ?? line.directionName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let destCode = (trip.destinationCode ?? "").uppercased()
                let matchesHint = destCode == hint
                    || rawDest.uppercased().contains(hint)
                    || (!hintName.isEmpty && rawDest.lowercased().contains(hintName))
                    || hint == "UN" && rawDest.lowercased().contains("union")
                    || hint == "EX" && rawDest.lowercased().contains("exhibition")
                let statusEnum = DepartureStatus(fromString: trip.status)
                let summary = GOAssistantDepartureItem(
                    id: "\(lineCode)-\(trip.departureTimeRaw ?? "--")-\(destCode)-\(trip.tripNumber ?? UUID().uuidString)",
                    time: trip.displayTime,
                    lineCode: lineCode,
                    lineName: lineName,
                    destination: cleanDestinationName(code: destCode, raw: rawDest),
                    platform: displayPlatform(trip.resolvedPlatform),
                    status: statusEnum.label,
                    isDelayed: statusEnum == .delayed || statusEnum == .cancelled,
                    tripNumber: trip.tripNumber,
                    departureDate: trip.departureDate
                )
                if matchesHint {
                    matched.append(summary)
                } else {
                    others.append(summary)
                }
            }
        }
        return matched.isEmpty ? others : matched
    }

    /// Clean, human station name for a trip terminus (drops raw "GT - " headsign prefixes).
    private static func cleanDestinationName(code: String, raw: String) -> String {
        if !code.isEmpty, let station = GOStation.station(forStopCode: code) {
            return station.contextMenuName
        }
        var name = raw
        for prefix in ["GT - ", "GT- ", "GT -", "GT-"] {
            if name.uppercased().hasPrefix(prefix.uppercased()) {
                name = String(name.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        return name.isEmpty ? "--" : name
    }

    /// Primary platform token only — drops "· was N" / "· Scheduled" tails for card display.
    private static func displayPlatform(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dotRange = text.range(of: "·") {
            text = String(text[..<dotRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return text.isEmpty ? nil : text
    }
}

/// Structured departure item for App Intents & Shortcuts snippet views.
struct GOAssistantDepartureItem: Identifiable, Sendable {
    let id: String
    let time: String
    let lineCode: String
    let lineName: String
    let destination: String
    let platform: String?
    let status: String
    let isDelayed: Bool
    let tripNumber: String?
    let departureDate: Date?
}
