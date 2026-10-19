import SwiftUI

@main
struct GO_Transit_Watch_Watch_AppApp: App {
    init() {
        WatchSessionStore.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
