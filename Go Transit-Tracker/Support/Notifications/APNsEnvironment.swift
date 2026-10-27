//
//  APNsEnvironment.swift
//  Go Transit-Tracker
//
//  Which APNs gateway this install's push tokens belong to.
//

import Foundation

enum APNsEnvironment {
    /// "sandbox" or "production", as the push server expects.
    ///
    /// Read from the signed provisioning profile rather than the build configuration:
    /// a Release build run from Xcode is development-signed, so its tokens are sandbox
    /// tokens, and sending them to production fails every push with BadDeviceToken.
    static let label: String = label(
        profileData: Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
    )

    /// App Store and TestFlight builds ship without an embedded profile and use production.
    static func label(profileData: Data?) -> String {
        guard let profileData, let entitlement = apsEnvironment(inProfile: profileData) else {
            #if targetEnvironment(simulator)
            return "sandbox"
            #else
            return "production"
            #endif
        }
        return entitlement == "development" ? "sandbox" : "production"
    }

    /// The profile is a signed CMS envelope around a plain XML plist; pull the plist out.
    private static func apsEnvironment(inProfile data: Data) -> String? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound),
                  format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return nil }
        return entitlements["aps-environment"] as? String
    }
}
