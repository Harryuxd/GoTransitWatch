//
//  FreePreviewRemoteConfig.swift
//  GO transit watch
//
//  Remote switch for the legacy 30-day free preview. Riders who installed before the
//  free-trial build keep an app-managed preview; publishing a grant in
//  https://gotransitwatch.ca/app-config.json gives each of them extra days, once:
//
//      { "freePreviewGrant": { "id": "2026-12-extra-30", "days": 30 } }
//
//  The app adds `days` on top of whatever the rider has left (20 days left → 50; an ended
//  preview → 30 from now) and shows a bottom sheet. Each `id` applies once per install, so a
//  later gift needs a new id. `null` stops new riders receiving it; riders who already got it
//  keep it. New installs (free-trial build) never get the preview, whatever the file says.
//  If the file can't be read, the last good value is kept.
//

import Foundation

enum FreePreviewRemoteConfig {
    static let url = URL(string: "https://gotransitwatch.ca/app-config.json")!
    /// A typo must not hand out months of free Pro.
    static let maximumGrantDays = 90
    static let foregroundRefreshInterval: TimeInterval = 60 * 60

    struct Grant: Codable, Equatable {
        let id: String
        let days: Int
    }

    private struct Payload: Decodable {
        let freePreviewGrant: Grant?
    }

    private enum Keys {
        static let grant = "monetization.remoteFreePreviewGrant"
        static let lastFetchedAt = "monetization.remoteFreePreviewFetchedAt"
    }

    static var cachedGrant: Grant? {
        guard let data = SharedDefaults.userDefaults().data(forKey: Keys.grant) else { return nil }
        return try? JSONDecoder().decode(Grant.self, from: data)
    }

    /// Parses the config file. Returns nil for malformed JSON so the cached value is kept;
    /// `.some(nil)` means "no grant". Grants with an empty id or out-of-range days are ignored.
    static func parse(_ data: Data) -> Grant?? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        guard let grant = payload.freePreviewGrant,
              !grant.id.trimmingCharacters(in: .whitespaces).isEmpty,
              (1...maximumGrantDays).contains(grant.days) else { return .some(nil) }
        return .some(grant)
    }

    /// Fetches the file and caches the grant. Returns true when the cached grant changed.
    @discardableResult
    static func refresh(minimumInterval: TimeInterval = 0, session: URLSession = .shared) async -> Bool {
        let store = SharedDefaults.userDefaults()
        if minimumInterval > 0,
           let last = store.object(forKey: Keys.lastFetchedAt) as? Date,
           Date().timeIntervalSince(last) < minimumInterval {
            return false
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let parsed = parse(data) else { return false }
        store.set(Date(), forKey: Keys.lastFetchedAt)
        let previous = cachedGrant
        setCachedGrant(parsed)
        return previous != parsed
    }

    static func setCachedGrant(_ grant: Grant?) {
        let store = SharedDefaults.userDefaults()
        if let grant, let data = try? JSONEncoder().encode(grant) {
            store.set(data, forKey: Keys.grant)
        } else {
            store.removeObject(forKey: Keys.grant)
        }
    }

    #if DEBUG
    static func resetForTesting() {
        let store = SharedDefaults.userDefaults()
        store.removeObject(forKey: Keys.grant)
        store.removeObject(forKey: Keys.lastFetchedAt)
    }
    #endif
}
