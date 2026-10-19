import SwiftUI

/// The onboarding lines & stations picker, reopened from Settings.
struct LinesAndStationsSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("notifications.serviceAlerts", store: SharedDefaults.userDefaults()) private var serviceAlerts = true

    var body: some View {
        NavigationStack {
            OnboardingFavouritesPage()
                .environmentObject(StationCatalog.shared)
                // The sheet is narrow even on iPad, so use the phone-sized title and width.
                .environment(\.horizontalSizeClass, .compact)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .fontWeight(.semibold)
                    }
                }
        }
        .onChange(of: settings.favoriteLineCodes.count + settings.favoriteStationCodes.count) { _, count in
            // Picking something means the rider wants these alerts again.
            if count > 0 { serviceAlerts = true }
        }
    }

    /// "2 lines · 3 stations", or "None".
    static func summary(lines: Int, stations: Int) -> String {
        var parts: [String] = []
        if lines > 0 { parts.append(lines == 1 ? "1 line" : "\(lines) lines") }
        if stations > 0 { parts.append(stations == 1 ? "1 station" : "\(stations) stations") }
        return parts.isEmpty ? "None" : parts.joined(separator: " · ")
    }
}
