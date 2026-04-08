import SwiftUI

// MARK: - Root Tab View
struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var appShellNavigation = AppShellNavigationModel()

    var body: some View {
        Group {
            if isPadRegularLayout(horizontalSizeClass) {
                NavigationSplitView {
                    List(AppSection.allCases, selection: $appShellNavigation.selectedSection) { section in
                        Label(section.title, systemImage: section.systemImage)
                            .tag(section)
                    }
                    .navigationTitle("Go Transit-Tracker")
                } detail: {
                    sectionView(for: appShellNavigation.selectedSection ?? .schedule)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                TabView(selection: selectedSectionBinding) {
                    ForEach(AppSection.allCases) { section in
                        sectionView(for: section)
                            .tabItem {
                                Label(section.title, systemImage: section.systemImage)
                            }
                            .tag(section)
                    }
                }
            }
        }
        .environmentObject(appShellNavigation)
        .tint(Color("GOGreen"))
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor.white
            UITabBar.appearance().standardAppearance   = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance
            if appShellNavigation.selectedSection == nil {
                appShellNavigation.selectedSection = .schedule
            }
        }
        .onOpenURL { url in
            guard let deepLink = SharedDefaults.deepLink(from: url) else { return }
            switch deepLink {
            case .route(let fromCode, let toCode):
                appShellNavigation.openRoute(fromCode: fromCode, toCode: toCode, settings: settings)
            case .paywall(let source):
                appShellNavigation.focusSchedule()
                entitlementManager.presentPaywall(
                    source: source,
                    bypassSessionLimit: source == .lockedWidget
                )
            }
        }
    }

    private var selectedSectionBinding: Binding<AppSection> {
        Binding(
            get: { appShellNavigation.selectedSection ?? .schedule },
            set: { appShellNavigation.selectedSection = $0 }
        )
    }

    @ViewBuilder
    private func sectionView(for section: AppSection) -> some View {
        switch section {
        case .schedule:
            GoView()
        case .map:
            MapView()
        case .union:
            UnionView()
        case .settings:
            SettingsView()
        }
    }
}
