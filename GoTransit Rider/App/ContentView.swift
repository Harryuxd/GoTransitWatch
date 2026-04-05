import SwiftUI

// MARK: - Root Tab View
struct RootTabView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            GoView()
                .tabItem {
                    Label("Go", systemImage: "arrow.right.circle.fill")
                }
                .tag(0)

            PlannerView()
                .tabItem {
                    Label("Plan Trip", systemImage: "map")
                }
                .tag(1)

            StopsView()
                .tabItem {
                    Label("Stops", systemImage: "mappin.and.ellipse")
                }
                .tag(2)

            AlertsView()
                .tabItem {
                    Label("Alerts", systemImage: "exclamationmark.triangle")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(4)
        }
        .tint(Color("GOGreen"))
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor.white
            UITabBar.appearance().standardAppearance   = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
        }
    }
}
