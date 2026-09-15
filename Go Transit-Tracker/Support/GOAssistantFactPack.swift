//
//  GOAssistantFactPack.swift
//  Go Transit-Tracker
//
//  Builds a focused fact pack + GoTrip cards for Ask GO. Only pulls parking /
//  amenities / alerts when the rider asks. Route questions honor tomorrow/tmr
//  and “around 5pm” via the same schedule load as Trips.
//

import Foundation
import CoreLocation

enum GOAssistantFactPack {
    /// Gather only what’s needed for this question, plus trip cards when relevant.
    @MainActor
    static func gather(
        question: String,
        context: GOAssistantContext
    ) async -> GOAssistantGatheredContext {
        let lower = question.lowercased()
        var sections: [String] = []
        var trips: [GOAssistantTripAttachment] = []
        var fromCode: String?
        var toCode: String?
        var whenLabel: String?

        let mentioned = GOAssistantTools.resolveStations(in: question)
        if !mentioned.isEmpty {
            sections.append(
                "Stations in question:\n"
                    + mentioned.map { "• \($0.name) (\($0.code))" }.joined(separator: "\n")
            )
        }

        let wantsNearest = lower.contains("nearest") || lower.contains("closest")
            || lower.contains("where am i") || lower.contains("near me")
        let wantsParking = lower.contains("park") || lower.contains("amenit") || lower.contains("washroom")
            || lower.contains("wifi") || lower.contains("facility") || lower.contains("facilities")
        let wantsAlerts = lower.contains("alert") || lower.contains("delay") || lower.contains("disrupt")
            || lower.contains("cancel")
        let wantsLines = lower.contains("which line") || lower.contains("what line")
        let wantsRoute = lower.contains("how do i get") || lower.contains("how to get")
            || lower.contains("next train") || lower.contains("next go")
            || lower.contains("depart") || lower.contains("leave")
            || lower.contains(" from ") || lower.contains(" to ")
            || mentioned.count >= 2

        if wantsNearest {
            sections.append("Nearest:\n" + GOAssistantTools.nearestStation(context: context))
        }

        if wantsParking {
            let code = mentioned.first?.code
                ?? resolveStationMention(in: question, fallback: context.fromCode ?? context.nearestCode)
            if let code {
                sections.append(await GOAssistantTools.stationFacilities(stopCode: code))
            }
        }

        if wantsAlerts {
            let line = extractLineCode(from: question)
            let stop = mentioned.first?.code
                ?? resolveStationMention(in: question, fallback: context.fromCode)
            sections.append(await GOAssistantTools.alertsSummary(lineCode: line, stopCode: stop))
        }

        if wantsLines {
            if let code = mentioned.first?.code
                ?? resolveStationMention(in: question, fallback: context.fromCode ?? context.nearestCode) {
                sections.append(GOAssistantTools.linesServing(stopCode: code))
            }
        }

        if wantsRoute {
            let pair = GOAssistantTools.extractRouteEndpoints(from: question)
                ?? {
                    // Mention order usually matches speech (“Union … Brampton”).
                    guard mentioned.count >= 2 else { return nil }
                    return (mentioned[0].code, mentioned[1].code)
                }()

            if let pair {
                fromCode = pair.from
                toCode = pair.to
                let serviceDate = parseServiceDate(from: question)
                let around = parseApproxTime(from: question, on: serviceDate)
                whenLabel = makeWhenLabel(serviceDate: serviceDate, around: around)

                let loaded = await loadCorridorTrips(
                    fromCode: pair.from,
                    toCode: pair.to,
                    serviceDate: serviceDate,
                    around: around,
                    limit: 3
                )
                trips = loaded

                let fromName = GOStation.station(forStopCode: pair.from)?.name ?? pair.from
                let toName = GOStation.station(forStopCode: pair.to)?.name ?? pair.to
                if loaded.isEmpty {
                    // No direct trains — explain why and offer nearby same-line stations / transfer.
                    let recovery = await recoverEmptyCorridor(
                        fromCode: pair.from,
                        toCode: pair.to,
                        serviceDate: serviceDate,
                        around: around,
                        whenLabel: whenLabel
                    )
                    sections.append(recovery.facts)
                    if !recovery.trips.isEmpty {
                        trips = recovery.trips
                        fromCode = recovery.fromCode ?? fromCode
                        toCode = recovery.toCode ?? toCode
                    }
                } else {
                    let lines = loaded.enumerated().map { index, trip in
                        let time = trip.departDate.formatted(date: .omitted, time: .shortened)
                        let arrive = trip.arrivalDate.formatted(date: .omitted, time: .shortened)
                        let plat = trip.platform.map { " · P\($0)" } ?? ""
                        return "\(index + 1). \(time)→\(arrive) \(trip.lineName ?? trip.lineCode ?? "GO") #\(trip.tripNumber ?? "—")\(plat) (\(trip.duration))"
                    }
                    sections.append(
                        "ACTION for rider: Take one of these trains \(fromName) → \(toName) (\(whenLabel ?? "requested")).\n"
                            + lines.joined(separator: "\n")
                            + "\n(The app UI already shows these as live train cards. Confirm the best option in one short sentence — do not re-list parking or amenities.)"
                    )
                }
            }
        }

        if sections.isEmpty {
            sections.append("No specific GO tools matched. Ask the rider to name two stations or a station amenity.")
        }

        return GOAssistantGatheredContext(
            facts: sections.joined(separator: "\n\n"),
            trips: trips,
            fromCode: fromCode,
            toCode: toCode,
            whenLabel: whenLabel
        )
    }

    // MARK: - Schedule load (same pipeline as Trips / commute)

    @MainActor
    private static func loadCorridorTrips(
        fromCode: String,
        toCode: String,
        serviceDate: Date,
        around: Date?,
        limit: Int
    ) async -> [GOAssistantTripAttachment] {
        guard let from = GOStation.station(forStopCode: fromCode),
              let to = GOStation.station(forStopCode: toCode),
              from.stopCode != to.stopCode else {
            return []
        }

        let viewModel = GoViewModel()
        viewModel.fromStation = from
        viewModel.toStation = to
        viewModel.selectedServiceDate = Calendar.current.startOfDay(for: serviceDate)
        await viewModel.loadTrips()

        var candidates = viewModel.trips.filter { $0.mode == .train }
        if let around {
            let window: TimeInterval = 90 * 60
            candidates = candidates
                .filter { abs($0.departDate.timeIntervalSince(around)) <= window }
                .sorted {
                    abs($0.departDate.timeIntervalSince(around))
                        < abs($1.departDate.timeIntervalSince(around))
                }
        } else if Calendar.current.isDateInToday(serviceDate) {
            let now = Date()
            candidates = candidates
                .filter { $0.departDate > now.addingTimeInterval(-2 * 60) }
                .sorted { $0.departDate < $1.departDate }
        } else {
            candidates = candidates.sorted { $0.departDate < $1.departDate }
        }

        return Array(candidates.prefix(limit)).map {
            GOAssistantTripAttachment(trip: $0, fromCode: from.stopCode, toCode: to.stopCode)
        }
    }

    // MARK: - Empty corridor recovery (nearby stations / transfer)

    private struct CorridorRecovery: Sendable {
        var facts: String
        var trips: [GOAssistantTripAttachment]
        var fromCode: String?
        var toCode: String?
    }

    /// When A→B has no trains, suggest a nearby station on a shared line or via Union.
    @MainActor
    private static func recoverEmptyCorridor(
        fromCode: String,
        toCode: String,
        serviceDate: Date,
        around: Date?,
        whenLabel: String?
    ) async -> CorridorRecovery {
        guard let from = GOStation.station(forStopCode: fromCode),
              let to = GOStation.station(forStopCode: toCode) else {
            return CorridorRecovery(
                facts: "No trains found for that corridor.",
                trips: [],
                fromCode: nil,
                toCode: nil
            )
        }

        let when = whenLabel ?? "requested time"
        let fromLines = Set(from.lines)
        let toLines = Set(to.lines)
        let shared = fromLines.intersection(toLines)

        var bullets: [String] = [
            "No direct trains \(from.name) → \(to.name) for \(when).",
            "Lines at \(from.contextMenuName): \(from.lines.joined(separator: ", ")).",
            "Lines at \(to.contextMenuName): \(to.lines.joined(separator: ", ")).",
        ]

        // Same line but empty window — try full day without the clock filter.
        if !shared.isEmpty, around != nil {
            let anyToday = await loadCorridorTrips(
                fromCode: from.stopCode,
                toCode: to.stopCode,
                serviceDate: serviceDate,
                around: nil,
                limit: 3
            )
            if !anyToday.isEmpty {
                let lines = anyToday.enumerated().map { index, trip in
                    let time = trip.departDate.formatted(date: .omitted, time: .shortened)
                    return "\(index + 1). \(time) \(trip.lineName ?? trip.lineCode ?? "GO")"
                }
                bullets.append(
                    "ACTION: No trains around that clock time, but these run \(from.contextMenuName) → \(to.contextMenuName) that day:\n"
                        + lines.joined(separator: "\n")
                )
                return CorridorRecovery(
                    facts: bullets.joined(separator: "\n"),
                    trips: anyToday,
                    fromCode: from.stopCode,
                    toCode: to.stopCode
                )
            }
        }

        // Nearby origin stations that share a line with the destination.
        let altOrigins = nearbyStationsSharingLines(
            near: from,
            requiredLines: toLines,
            excluding: [from.stopCode, to.stopCode],
            limit: 3
        )
        // Nearby destination stations that share a line with the origin.
        let altDestinations = nearbyStationsSharingLines(
            near: to,
            requiredLines: fromLines,
            excluding: [from.stopCode, to.stopCode],
            limit: 3
        )

        if !altOrigins.isEmpty {
            let originLoc = CLLocation(latitude: from.latitude, longitude: from.longitude)
            let list = altOrigins.map {
                let km = String(format: "%.1f", $0.distance(from: originLoc) / 1000)
                let sharedLine = Set($0.lines).intersection(toLines).sorted().joined(separator: "/")
                return "• \($0.name) (\(km) km) — \(sharedLine) toward \(to.contextMenuName)"
            }.joined(separator: "\n")
            bullets.append("Closer boarding options that reach \(to.contextMenuName):\n\(list)")
        }

        if !altDestinations.isEmpty {
            let destLoc = CLLocation(latitude: to.latitude, longitude: to.longitude)
            let list = altDestinations.map {
                let km = String(format: "%.1f", $0.distance(from: destLoc) / 1000)
                let sharedLine = Set($0.lines).intersection(fromLines).sorted().joined(separator: "/")
                return "• \($0.name) (\(km) km from destination) — on \(sharedLine) from \(from.contextMenuName)"
            }.joined(separator: "\n")
            bullets.append("Closer get-off options from \(from.contextMenuName):\n\(list)")
        }

        // Prefer loading real cards for the nearest workable alternate origin.
        if let bestOrigin = altOrigins.first {
            let altTrips = await loadCorridorTrips(
                fromCode: bestOrigin.stopCode,
                toCode: to.stopCode,
                serviceDate: serviceDate,
                around: around,
                limit: 3
            )
            if !altTrips.isEmpty {
                bullets.append(
                    "ACTION: Board at \(bestOrigin.contextMenuName) instead of \(from.contextMenuName) — cards below are \(bestOrigin.contextMenuName) → \(to.contextMenuName)."
                )
                return CorridorRecovery(
                    facts: bullets.joined(separator: "\n"),
                    trips: altTrips,
                    fromCode: bestOrigin.stopCode,
                    toCode: to.stopCode
                )
            }
        }

        if let bestDest = altDestinations.first {
            let altTrips = await loadCorridorTrips(
                fromCode: from.stopCode,
                toCode: bestDest.stopCode,
                serviceDate: serviceDate,
                around: around,
                limit: 3
            )
            if !altTrips.isEmpty {
                bullets.append(
                    "ACTION: Ride \(from.contextMenuName) → \(bestDest.contextMenuName) (near \(to.contextMenuName)) — cards below."
                )
                return CorridorRecovery(
                    facts: bullets.joined(separator: "\n"),
                    trips: altTrips,
                    fromCode: from.stopCode,
                    toCode: bestDest.stopCode
                )
            }
        }

        // Different lines — suggest Union transfer when both serve the hub.
        let union = GOStation.station(forStopCode: "UN")
        if shared.isEmpty,
           let union,
           from.lines.contains(where: { union.lines.contains($0) }),
           to.lines.contains(where: { union.lines.contains($0) }) {
            bullets.append(
                "ACTION: These are on different GO lines. Typical path: \(from.contextMenuName) → Union → \(to.contextMenuName). Ask for “next trains to Union from \(from.contextMenuName)” next."
            )
            let toUnion = await loadCorridorTrips(
                fromCode: from.stopCode,
                toCode: "UN",
                serviceDate: serviceDate,
                around: around,
                limit: 3
            )
            if !toUnion.isEmpty {
                bullets.append("Showing first-leg cards: \(from.contextMenuName) → Union.")
                return CorridorRecovery(
                    facts: bullets.joined(separator: "\n"),
                    trips: toUnion,
                    fromCode: from.stopCode,
                    toCode: "UN"
                )
            }
        }

        if shared.isEmpty {
            bullets.append(
                "ACTION: Tell the rider there is no one-seat ride; suggest the closest alternate station above or a Union transfer."
            )
        } else {
            bullets.append(
                "ACTION: Same line, but nothing in that window — suggest checking a wider time or the next service day."
            )
        }

        return CorridorRecovery(
            facts: bullets.joined(separator: "\n"),
            trips: [],
            fromCode: nil,
            toCode: nil
        )
    }

    /// Stations near `near` that share at least one line in `requiredLines`, within 30 km.
    private static func nearbyStationsSharingLines(
        near: GOStation,
        requiredLines: Set<String>,
        excluding: [String],
        limit: Int
    ) -> [GOStation] {
        let origin = CLLocation(latitude: near.latitude, longitude: near.longitude)
        let excluded = Set(excluding.map { $0.uppercased() })
        return GOStation.all
            .filter { station in
                guard !excluded.contains(station.stopCode.uppercased()) else { return false }
                guard !Set(station.lines).intersection(requiredLines).isEmpty else { return false }
                return station.distance(from: origin) <= 30_000
            }
            .sorted { $0.distance(from: origin) < $1.distance(from: origin) }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: - Time / date parsing

    /// “tomorrow” / “tmr” / “tmrw” → next calendar day; else today.
    static func parseServiceDate(from question: String, now: Date = Date()) -> Date {
        let lower = question.lowercased()
        let calendar = Calendar.current
        if lower.contains("tomorrow") || lower.contains("tmrw") || lower.contains("tmr")
            || lower.contains("tmorrow") {
            return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
                ?? now
        }
        return calendar.startOfDay(for: now)
    }

    /// “around 5pm”, “5:00 pm”, “17:00” → absolute Date on the service day.
    static func parseApproxTime(from question: String, on serviceDate: Date) -> Date? {
        let lower = question.lowercased()
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: serviceDate)

        if let (hour, minute) = parseClock(in: lower) {
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }

        // Compact 24h HHmm when preceded by around/at/by
        if lower.contains("around") || lower.contains(" at ") || lower.contains("by ") {
            if let match = lower.range(of: #"\b([01]?\d|2[0-3])([0-5]\d)\b"#, options: .regularExpression) {
                let digits = String(lower[match]).filter(\.isNumber)
                if digits.count == 3 || digits.count == 4 {
                    let padded = digits.count == 3 ? "0" + digits : digits
                    let h = Int(padded.prefix(2)) ?? 0
                    let m = Int(padded.suffix(2)) ?? 0
                    if (0..<24).contains(h), (0..<60).contains(m) {
                        return calendar.date(bySettingHour: h, minute: m, second: 0, of: day)
                    }
                }
            }
        }
        return nil
    }

    private static func parseClock(in lower: String) -> (Int, Int)? {
        // 5:30pm / 5:30 pm
        let ns = lower as NSString
        let patternColon = #"(\d{1,2}):(\d{2})\s*(a\.?m\.?|p\.?m\.?)"#
        if let regex = try? NSRegularExpression(pattern: patternColon),
           let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           match.numberOfRanges >= 4 {
            let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
            let m = Int(ns.substring(with: match.range(at: 2))) ?? 0
            let meridiem = ns.substring(with: match.range(at: 3))
            return normalize12h(h, m, meridiem: meridiem)
        }

        let patternHour = #"(\d{1,2})\s*(a\.?m\.?|p\.?m\.?)"#
        if let regex = try? NSRegularExpression(pattern: patternHour),
           let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
           match.numberOfRanges >= 3 {
            let h = Int(ns.substring(with: match.range(at: 1))) ?? 0
            let meridiem = ns.substring(with: match.range(at: 2))
            return normalize12h(h, 0, meridiem: meridiem)
        }
        return nil
    }

    private static func normalize12h(_ hour: Int, _ minute: Int, meridiem: String) -> (Int, Int)? {
        guard (1...12).contains(hour), (0..<60).contains(minute) else { return nil }
        let isPM = meridiem.contains("p")
        var h = hour % 12
        if isPM { h += 12 }
        return (h, minute)
    }

    private static func makeWhenLabel(serviceDate: Date, around: Date?) -> String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(serviceDate) {
            day = "Today"
        } else if calendar.isDateInTomorrow(serviceDate) {
            day = "Tomorrow"
        } else {
            day = serviceDate.formatted(date: .abbreviated, time: .omitted)
        }
        if let around {
            return "\(day) around \(around.formatted(date: .omitted, time: .shortened))"
        }
        return day
    }

    private static func resolveStationMention(in question: String, fallback: String?) -> String? {
        if let first = GOAssistantTools.resolveStations(in: question).first {
            return first.code
        }
        return fallback.flatMap { GOAssistantTools.resolveStopCode($0) ?? $0 }
    }

    private static func extractLineCode(from question: String) -> String? {
        let known = [" LW ", " LE ", " KI ", " ST ", " RH ", " MI ", " BL "]
        let padded = " \(question.uppercased()) "
        for code in known where padded.contains(code) {
            return code.trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}
