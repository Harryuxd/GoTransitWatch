import Foundation

/// Public, versioned trip links contain service details only — never a rider or tracking session.
enum TripShareLink {
    static let host = "gotransitwatch.ca"
    // Keep previously shared links working, including either domain's www alias.
    static let supportedHosts: Set<String> = [host, "www.gotransitwatch.ca", "gotrainwatch.ca", "www.gotrainwatch.ca"]

    static func url(from: GOStation, to: GOStation, trip: GoViewModel.GoTrip, depart: Date, arrive: Date) -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/trip"
        parts.queryItems = [
            .init(name: "v", value: "1"),
            .init(name: "from", value: from.stopCode),
            .init(name: "to", value: to.stopCode),
            .init(name: "fromName", value: from.displayName),
            .init(name: "toName", value: to.displayName),
            .init(name: "depart", value: String(Int(depart.timeIntervalSince1970))),
            .init(name: "arrive", value: String(Int(arrive.timeIntervalSince1970))),
            .init(name: "mode", value: trip.mode == .bus ? "bus" : "train"),
        ]
        if let number = trip.tripNumber, !number.isEmpty { parts.queryItems?.append(.init(name: "trip", value: number)) }
        if let line = trip.lineCode, !line.isEmpty { parts.queryItems?.append(.init(name: "line", value: line)) }
        // The host and path are constants and URLComponents escapes all parameter values.
        return parts.url!
    }

    static func pendingTrip(from url: URL) -> PendingTripDeepLink? {
        guard url.absoluteString.utf8.count <= 4096,
              (url.scheme == "https" && supportedHosts.contains(url.host ?? "") && url.path == "/trip" && url.port == nil)
                || (SharedDefaults.supportsDeepLinkScheme(url.scheme) && url.host == "shared-trip"),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else { return nil }
        let items = parts.queryItems ?? []
        guard Set(items.map(\.name)).count == items.count else { return nil }
        func value(_ key: String) -> String? { items.first { $0.name == key }?.value }
        func identifier(_ text: String?) -> Bool {
            guard let text else { return false }
            return text.range(of: "^[A-Za-z0-9_-]{1,32}$", options: .regularExpression) != nil
        }
        guard value("v") == "1",
              let from = value("from"), let to = value("to"), from != to,
              identifier(from), identifier(to),
              let departRaw = value("depart"), let arriveRaw = value("arrive"),
              let depart = Double(departRaw), let arrive = Double(arriveRaw),
              depart.isFinite, arrive.isFinite, depart.rounded() == depart, arrive.rounded() == arrive,
              depart >= 1_577_836_800, arrive <= 4_102_444_800,
              arrive > depart, arrive - depart <= 86_400,
              let mode = value("mode"), ["train", "bus"].contains(mode),
              value("trip") == nil || identifier(value("trip")),
              value("line") == nil || identifier(value("line")) else { return nil }
        return PendingTripDeepLink(
            fromCode: from, toCode: to, tripNumber: value("trip"),
            departDate: Date(timeIntervalSince1970: depart), arrivalDate: Date(timeIntervalSince1970: arrive),
            lineCode: value("line"), lineName: GOLine.find(code: value("line"))?.name,
            platformText: nil, serviceMode: mode, isSharedTrip: true
        )
    }

    static func dateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.setLocalizedDateFormatFromTemplate("EEE MMM d yyyy")
        return formatter.string(from: date)
    }

    static func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.setLocalizedDateFormatFromTemplate("j mm")
        return formatter.string(from: date)
    }
}
