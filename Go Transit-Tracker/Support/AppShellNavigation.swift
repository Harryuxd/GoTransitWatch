import SwiftUI
import Combine

enum AppSection: Int, CaseIterable, Hashable, Identifiable {
    case schedule
    case map
    case union
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .schedule:
            return "Schedule"
        case .map:
            return "Map"
        case .union:
            return "Union"
        case .settings:
            return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .schedule:
            return "calendar"
        case .map:
            return "map"
        case .union:
            return "building.2"
        case .settings:
            return "gearshape"
        }
    }
}

@MainActor
final class AppShellNavigationModel: ObservableObject {
    @Published var selectedSection: AppSection? = .schedule

    func openRoute(fromCode: String, toCode: String, settings: AppSettings) {
        selectedSection = .schedule
        settings.lastFromStopCode = fromCode
        settings.lastToStopCode = toCode

        NotificationCenter.default.post(
            name: SharedDefaults.widgetRouteRequestedNotification,
            object: nil,
            userInfo: [
                "fromCode": fromCode,
                "toCode": toCode,
            ]
        )
    }

    func focusSchedule() {
        selectedSection = .schedule
    }
}

func isPadRegularLayout(_ horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
    UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
}

func activeBinding(_ binding: Binding<Bool>, when isActive: Bool) -> Binding<Bool> {
    Binding(
        get: { isActive && binding.wrappedValue },
        set: { newValue in
            if isActive {
                binding.wrappedValue = newValue
            }
        }
    )
}

enum IPadPolish {
    static let railWidth: CGFloat = 372
    static let panelSpacing: CGFloat = 28
    static let cardSpacing: CGFloat = 22
    static let cardPadding: CGFloat = 22
    static let cardCornerRadius: CGFloat = 28
    static let quietCardCornerRadius: CGFloat = 24
    static let sidePanelWidth: CGFloat = 360
    static let sectionSpacing: CGFloat = 14
    static let shadowColor = Color.black.opacity(0.055)
    static let shadowRadius: CGFloat = 18
    static let shadowYOffset: CGFloat = 6
}
