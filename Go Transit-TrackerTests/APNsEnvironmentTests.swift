import XCTest
@testable import Go_Transit_Tracker

final class APNsEnvironmentTests: XCTestCase {
    /// A provisioning profile is a signed envelope with the plist inside; fake the binary around it.
    private func profile(apsEnvironment: String?) -> Data {
        let entitlement = apsEnvironment.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Name</key><string>Dev</string>\
        <key>Entitlements</key><dict>\(entitlement)</dict></dict></plist>
        """
        return Data([0x30, 0x82, 0x4E, 0x1F, 0x06, 0x09]) + Data(plist.utf8) + Data([0xA0, 0x82, 0x0D, 0x00])
    }

    func testDevelopmentSignedBuildUsesSandboxEvenInRelease() {
        XCTAssertEqual(APNsEnvironment.label(profileData: profile(apsEnvironment: "development")), "sandbox")
    }

    func testDistributionSignedBuildUsesProduction() {
        XCTAssertEqual(APNsEnvironment.label(profileData: profile(apsEnvironment: "production")), "production")
    }

    func testProfileWithoutPushEntitlementFallsBackLikeAMissingProfile() {
        XCTAssertEqual(
            APNsEnvironment.label(profileData: profile(apsEnvironment: nil)),
            APNsEnvironment.label(profileData: nil)
        )
    }
}
