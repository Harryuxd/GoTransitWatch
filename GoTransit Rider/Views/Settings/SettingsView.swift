import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        NavigationStack {
            Form {
                Section("Display") {
                    Picker("Time Format", selection: $settings.timeFormat) {
                        ForEach(AppSettings.TimeFormat.allCases) { format in
                            Text("\(format.title) (\(format.sample))")
                                .tag(format)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section {
                    Toggle("Auto-switch FROM station using location", isOn: $settings.allowAutoSwitchFromStation)
                    Toggle("Show buses by default", isOn: $settings.showBusesByDefault)
                    Toggle("Auto-refresh live departures", isOn: $settings.autoRefreshDepartures)
                } header: {
                    Text("Departures")
                } footer: {
                    Text("When auto-switch is on, the GO screen keeps your FROM station aligned with the nearest station detected from your location.")
                }

                Section {
                    Toggle("Prefer nearby stations in pickers", isOn: $settings.preferNearbyStations)
                } header: {
                    Text("Stations")
                } footer: {
                    Text("Nearby sorting uses your current location when permission is available.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
