import FirebaseCore

/// The app owns default Firebase initialization. A one-time initializer avoids
/// querying Firebase's getters, which log errors before the first configuration.
@MainActor
enum FirebaseBootstrap {
    private static let configuration: Void = {
        FirebaseApp.configure()
    }()

    static func configureIfNeeded() {
        _ = configuration
    }
}
