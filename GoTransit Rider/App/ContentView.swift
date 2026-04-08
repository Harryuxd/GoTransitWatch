import SwiftUI

// MARK: - Root Tab View
struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            GoView()
                .tabItem {
                    Label("Schedule", systemImage: "calendar")
                }
                .tag(0)

            MapView()
                .tabItem {
                    Label("Map", systemImage: "map")
                }
                .tag(1)

            UnionView()
                .tabItem {
                    Label("Union", systemImage: "building.2")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(3)
        }
        .tint(Color("GOGreen"))
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor.white
            UITabBar.appearance().standardAppearance   = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
        .onOpenURL { url in
            guard let deepLink = SharedDefaults.deepLink(from: url) else { return }
            switch deepLink {
            case .route(let fromCode, let toCode):
                selectedTab = 0
                settings.lastFromStopCode = fromCode
                settings.lastToStopCode = toCode
                DispatchQueue.main.async {
                    NotificationCenter.default.post(
                        name: SharedDefaults.widgetRouteRequestedNotification,
                        object: nil,
                        userInfo: [
                            "fromCode": fromCode,
                            "toCode": toCode,
                        ]
                    )
                }
            case .paywall(let source):
                selectedTab = 0
                entitlementManager.presentPaywall(
                    source: source,
                    bypassSessionLimit: source == .lockedWidget
                )
            }
        }
    }
}
