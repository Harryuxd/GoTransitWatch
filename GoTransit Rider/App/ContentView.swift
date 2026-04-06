import SwiftUI

// MARK: - Root Tab View
struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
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
            guard let route = SharedDefaults.route(from: url) else { return }
            selectedTab = 0
            settings.lastFromStopCode = route.fromCode
            settings.lastToStopCode = route.toCode
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: SharedDefaults.widgetRouteRequestedNotification,
                    object: nil,
                    userInfo: [
                        "fromCode": route.fromCode,
                        "toCode": route.toCode,
                    ]
                )
            }
        }
    }
}
