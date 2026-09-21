//
//  LegalDocuments.swift
//  Go Transit-Tracker
//
//  In-app Privacy Policy and Terms & Support sheets, plus the public Vercel
//  URLs used for App Store Connect once legal-site/ is deployed.
//

import SwiftUI

/// Hosted legal pages from `legal-site/` after Vercel deploy.
/// Replace `baseURL` with your production domain, then App Store Connect can
/// point at `/privacy` and `/terms`.
enum LegalWebLinks {
    /// Root of the legal site (no trailing slash).
    static let baseURL = URL(string: "https://legal-site-azure.vercel.app")!

    static var privacyPolicy: URL {
        baseURL.appendingPathComponent("privacy")
    }

    static var termsAndSupport: URL {
        baseURL.appendingPathComponent("terms")
    }
}

enum LegalDocument: String, Identifiable {
    case privacyPolicy
    case termsAndSupport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privacyPolicy:
            return "Privacy Policy"
        case .termsAndSupport:
            return "Terms & Support"
        }
    }

    /// Public web mirror for ASC / external sharing.
    var webURL: URL {
        switch self {
        case .privacyPolicy:
            return LegalWebLinks.privacyPolicy
        case .termsAndSupport:
            return LegalWebLinks.termsAndSupport
        }
    }
}

struct LegalDocumentView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let document: LegalDocument

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                HStack {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Last updated: September 2026")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.5))
                            .padding(.top, 4)

                        ForEach(document.sections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.heading)
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.black)
                                Text(section.body)
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(Color.black.opacity(0.72))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: isPadLayout ? 760 : .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
            }
            .background(Color.white.ignoresSafeArea())
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Color.white, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.black)
                }
            }
        }
        .preferredColorScheme(.light)
    }
}

private struct LegalSection: Identifiable {
    let id = UUID()
    let heading: String
    let body: String
}

private extension LegalDocument {
    var sections: [LegalSection] {
        switch self {
        case .privacyPolicy:
            return [
                LegalSection(
                    heading: "Overview",
                    body: "\(AppBranding.displayName) helps you browse GO Transit schedules, map routes, Union departures, widgets, and trip reminders. We collect only the minimum information needed to provide those features and keep the app running reliably."
                ),
                LegalSection(
                    heading: "What The App Accesses",
                    body: "• Location — Used only when you enable nearby station sorting or auto-switching your departure station. Never tracked in the background without explicit user action.\n• Calendar — Used only when you tap Add to Calendar for a scheduled trip.\n• Notifications & Live Activities — Used only when you create departure reminders or pin active train tracking.\n• Subscription Status — Verified securely through Apple's StoreKit APIs to unlock GO Train Watch Pro features."
                ),
                LegalSection(
                    heading: "Zero Advertising & Zero Tracking",
                    body: "The app contains no third-party advertising SDKs, does not display an App Tracking Transparency prompt, and never sells, rents, or shares personal data with data brokers or marketing networks."
                ),
                LegalSection(
                    heading: "Data Sharing & Metrolinx Open Data",
                    body: "Transit data requests connect directly to Metrolinx Open Data public services so the app can retrieve schedules, live vehicle positions, and service alerts. Subscription purchases are securely processed by Apple."
                ),
                LegalSection(
                    heading: "Your Controls",
                    body: "You can revoke location, calendar, or notification permissions at any time in iOS Settings. You can manage or cancel your GO Train Watch Pro subscription in your Apple ID subscription settings."
                ),
                LegalSection(
                    heading: "Contact & Support",
                    body: "For any questions regarding your data, privacy, or technical support, contact us directly at harryux@outlook.com."
                ),
            ]
        case .termsAndSupport:
            return [
                LegalSection(
                    heading: "Service Terms",
                    body: "\(AppBranding.displayName) is provided as an independent companion tool for live schedule lookup, Union Station departures, Dynamic Island widgets, and commute notifications. Transit platform information, delays, and service updates depend on third-party Metrolinx Open Data services and are provided as-is without guarantee."
                ),
                LegalSection(
                    heading: "GO Train Watch Pro In-App Purchases",
                    body: "• Included Features: Live Platform Numbers, Dynamic Island Live Activities, Lock Screen widgets, and unlimited train tracking.\n• Yearly Subscriptions: Billed through Apple App Store subscriptions. Subscriptions renew automatically unless cancelled in iOS Settings at least 24 hours before the end of the current period.\n• Lifetime Purchase: A one-time non-consumable purchase unlocking all Pro features permanently with no recurring charges."
                ),
                LegalSection(
                    heading: "Managing Billing & Refunds",
                    body: "You can restore purchases anytime via the in-app restore button and manage or cancel subscriptions in your Apple ID settings. All payments and refunds are handled directly by Apple under App Store terms."
                ),
                LegalSection(
                    heading: "Support & Feedback",
                    body: "For technical assistance, bug reports, or feature requests, reach out to harryux@outlook.com from the in-app feedback button. Include your route, device model, and iOS version so we can assist promptly."
                ),
            ]
        }
    }
}
