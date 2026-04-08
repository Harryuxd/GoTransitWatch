import SwiftUI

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
                            .foregroundStyle(Color("GOGreen"))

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
                    body: "Go Transit-Tracker helps you browse GO Transit schedules, map routes, Union departures, widgets, and trip reminders. We collect only the information needed to provide those features and to keep the app working reliably."
                ),
                LegalSection(
                    heading: "Data We Use",
                    body: "Location is used only when you enable nearby station sorting or auto-switching your departure station. Calendar access is used only when you choose Add to Calendar. Notifications and Live Activities are used only when you create trip reminders. Subscription status is checked through Apple's StoreKit APIs to unlock GO Rider Pro features."
                ),
                LegalSection(
                    heading: "Ads",
                    body: "The free version of Go Transit-Tracker shows Google AdMob ads. This release is configured for non-personalized ads and does not add an in-app tracking permission prompt. We do not sell your personal information."
                ),
                LegalSection(
                    heading: "Data Sharing",
                    body: "Transit data requests are sent to Metrolinx Open Data services so the app can load schedules, departures, and service updates. Ad requests are sent to Google AdMob in the free experience. Subscription purchases are processed by Apple. Support emails are sent only when you choose to contact support."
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
                    body: "Go Transit-Tracker is provided as a transit companion tool for schedule lookup, route planning, live departures, widgets, and reminder features. Transit times, platforms, and service status depend on third-party data sources and may change without notice."
                ),
                LegalSection(
                    heading: "GO Rider Pro",
                    body: "GO Rider Pro is an auto-renewing monthly subscription sold through Apple. It unlocks widgets, trip reminders, favorites, and ad removal. A one-month introductory trial may be available. Payment is charged to your Apple Account after the trial ends and renews automatically unless cancelled at least 24 hours before the current period ends."
                ),
                LegalSection(
                    heading: "Managing Billing",
                    body: "You can restore purchases in the paywall and manage or cancel your subscription from App Store subscription settings. Free trial eligibility, billing, refunds, and subscription management are handled by Apple under App Store terms."
                ),
                LegalSection(
                    heading: "Support",
                    body: "For support, bug reports, or subscription questions, contact harryux@outlook.com from the in-app support button. Include your route, device, iOS version, and what went wrong so we can help faster."
                ),
            ]
        }
    }
}
