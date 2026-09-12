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
                    VStack(alignment: .leading, spacing: 18) {
                        Text(document.title)
                            .font(.system(size: 28, weight: .black, design: .rounded))
                            .foregroundStyle(Color.lime)

                        ForEach(document.sections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.heading)
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                Text(section.body)
                                    .font(.system(size: 15, weight: .regular))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: isPadLayout ? 760 : .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                }
            }
        }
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
                    body: "\(AppBranding.displayName) helps you browse GO Transit schedules, map routes, Union departures, widgets, and trip reminders. We collect only the information needed to provide those features and to keep the app working reliably."
                ),
                LegalSection(
                    heading: "Data We Use",
                    body: "Location is used only when you enable nearby station sorting or auto-switching your departure station. Calendar access is used only when you choose Add to Calendar. Notifications and Live Activities are used only when you create trip reminders. Subscription status is checked through Apple's StoreKit APIs to unlock GO Rider Pro features."
                ),
                LegalSection(
                    heading: "Tracking",
                    body: "The app does not use an advertising SDK, does not show an App Tracking Transparency prompt, and does not intentionally track users across apps or websites for advertising."
                ),
                LegalSection(
                    heading: "Data Sharing",
                    body: "Transit data requests are sent to Metrolinx Open Data services so the app can load schedules, departures, and service updates. Subscription purchases are processed by Apple. Support emails are sent only when you choose to contact support."
                ),
                LegalSection(
                    heading: "Your Choices",
                    body: "You can decline location, calendar, and notification access at any time in iOS Settings. You can manage or cancel your GO Rider Pro subscription in your Apple ID subscription settings. If you need help, contact harryux@outlook.com."
                ),
            ]
        case .termsAndSupport:
            return [
                LegalSection(
                    heading: "Service Terms",
                    body: "\(AppBranding.displayName) is provided as a transit companion tool for schedule lookup, route planning, live departures, widgets, and reminder features. Transit times, platforms, and service status depend on third-party data sources and may change without notice."
                ),
                LegalSection(
                    heading: "GO Rider Pro",
                    body: "GO Rider Pro Yearly is an auto-renewing subscription sold through Apple. It unlocks Home Screen widgets, platform numbers on departures and trip details, trip reminders and Live Activities, and train tracking on the Tracked tab. New installs receive full Pro access for the first 30 days automatically — no signup required. After that period, payment is charged to your Apple Account when you subscribe and renews each year unless cancelled at least 24 hours before the current period ends. GO Rider Pro Lifetime is a one-time purchase that permanently unlocks the same features."
                ),
                LegalSection(
                    heading: "Managing Billing",
                    body: "You can restore purchases in the paywall and manage or cancel your subscription from App Store subscription settings. Billing, refunds, and subscription management are handled by Apple under App Store terms."
                ),
                LegalSection(
                    heading: "Support",
                    body: "For support, bug reports, or subscription questions, contact harryux@outlook.com from the in-app support button. Include your route, device, iOS version, and what went wrong so we can help faster."
                ),
            ]
        }
    }
}
