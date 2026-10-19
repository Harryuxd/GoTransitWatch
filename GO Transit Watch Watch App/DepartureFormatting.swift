import Foundation

extension WidgetDepartureItem {
    /// "Plat 5", "Plat 5 | 6" — short form of the iPhone badge so it fits the watch.
    var watchPlatformText: String? {
        guard mode == .train, let badge = badgeText, !usesPlatformPlaceholder else { return nil }
        return badge.replacingOccurrences(of: "Platform ", with: "Plat ")
    }

    /// True when the platform is a prediction rather than the posted one.
    var isPlatformPredicted: Bool {
        (platform ?? "").isEmpty
    }

    func countdownText(now: Date = Date()) -> String {
        let minutes = Int(ceil(departDate.timeIntervalSince(now) / 60))
        if minutes <= 0 { return "Now" }
        if minutes < 60 { return "in \(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "in \(h) h" : "in \(h) h \(m) min"
    }

    var durationText: String? {
        guard let arrivalDate else { return nil }
        let minutes = Int(arrivalDate.timeIntervalSince(departDate) / 60)
        guard minutes > 0 else { return nil }
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }
}

extension TripReminderPayload {
    /// Lets a saved trip reuse the departure UI (`TripDetailView`).
    var asDepartureItem: WidgetDepartureItem {
        WidgetDepartureItem(
            id: id,
            tripNumber: tripNumber,
            lineCode: lineCode,
            lineName: lineName,
            departDate: departureDate,
            status: DepartureStatus(fromString: statusLabel),
            statusDetail: statusDetail,
            mode: mode == "bus" ? .bus : .train,
            platform: platformText,
            predictedPlatform: nil,
            fareSummary: nil,
            isExpress: isExpress,
            arrivalDate: arrivalDate
        )
    }
}
