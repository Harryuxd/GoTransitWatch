import SwiftUI

/// Route list that opens straight into the first route, so the next train is on screen at launch
/// (one tap or less, per the watchOS guidelines). The back button returns to the route list.
struct RootView: View {
    @StateObject private var store = WatchRoutesStore()
    @State private var path: [WatchRoute] = []
    @State private var didAutoOpen = false

    var body: some View {
        NavigationStack(path: $path) {
            List(store.routes) { route in
                NavigationLink(value: route) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(route.fromName)
                            .font(.headline)
                        Label(route.toName, systemImage: "arrow.right")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(2)
                }
                .accessibilityLabel("\(route.fromName) to \(route.toName)")
            }
            .navigationTitle("Routes")
            .navigationDestination(for: WatchRoute.self) { route in
                DeparturesView(route: route)
            }
        }
        .tint(WatchTheme.accent)
        .onAppear {
            guard !didAutoOpen, let first = store.routes.first else { return }
            didAutoOpen = true
            path = [first]
        }
    }
}
