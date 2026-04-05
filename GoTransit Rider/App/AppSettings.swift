import Foundation
import Combine

@MainActor
final class AppSettings: ObservableObject {
    enum TimeFormat: String, CaseIterable, Identifiable {
        case twelveHour
        case twentyFourHour

        var id: String { rawValue }

        var title: String {
            switch self {
            case .twelveHour: "12-hour"
            case .twentyFourHour: "24-hour"
            }
        }

        var sample: String {
            switch self {
            case .twelveHour: "8:15 AM"
            case .twentyFourHour: "08:15"
            }
        }

        var dateFormat: String {
            switch self {
            case .twelveHour: "h:mm a"
            case .twentyFourHour: "HH:mm"
            }
        }
    }

    static let shared = AppSettings()

    @Published var timeFormat: TimeFormat {
        didSet { defaults.set(timeFormat.rawValue, forKey: Keys.timeFormat) }
    }

    @Published var allowAutoSwitchFromStation: Bool {
        didSet { defaults.set(allowAutoSwitchFromStation, forKey: Keys.allowAutoSwitchFromStation) }
    }

    @Published var showBusesByDefault: Bool {
        didSet { defaults.set(showBusesByDefault, forKey: Keys.showBusesByDefault) }
    }

    @Published var preferNearbyStations: Bool {
        didSet { defaults.set(preferNearbyStations, forKey: Keys.preferNearbyStations) }
    }

    @Published var autoRefreshDepartures: Bool {
        didSet { defaults.set(autoRefreshDepartures, forKey: Keys.autoRefreshDepartures) }
    }

    @Published var lastFromStopCode: String? {
        didSet {
            if let value = lastFromStopCode {
                defaults.set(value, forKey: Keys.lastFromStopCode)
            } else {
                defaults.removeObject(forKey: Keys.lastFromStopCode)
            }
        }
    }

    @Published var lastToStopCode: String? {
        didSet {
            if let value = lastToStopCode {
                defaults.set(value, forKey: Keys.lastToStopCode)
            } else {
                defaults.removeObject(forKey: Keys.lastToStopCode)
            }
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let timeFormat = "settings.timeFormat"
        static let allowAutoSwitchFromStation = "settings.allowAutoSwitchFromStation"
        static let showBusesByDefault = "settings.showBusesByDefault"
        static let preferNearbyStations = "settings.preferNearbyStations"
        static let autoRefreshDepartures = "settings.autoRefreshDepartures"
        static let lastFromStopCode = "settings.lastFromStopCode"
        static let lastToStopCode = "settings.lastToStopCode"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedFormat = defaults.string(forKey: Keys.timeFormat)
        timeFormat = TimeFormat(rawValue: storedFormat ?? "") ?? .twelveHour
        allowAutoSwitchFromStation = defaults.object(forKey: Keys.allowAutoSwitchFromStation) as? Bool ?? true
        showBusesByDefault = defaults.object(forKey: Keys.showBusesByDefault) as? Bool ?? true
        preferNearbyStations = defaults.object(forKey: Keys.preferNearbyStations) as? Bool ?? true
        autoRefreshDepartures = defaults.object(forKey: Keys.autoRefreshDepartures) as? Bool ?? true
        lastFromStopCode = defaults.string(forKey: Keys.lastFromStopCode)
        lastToStopCode = defaults.string(forKey: Keys.lastToStopCode)
    }
}
