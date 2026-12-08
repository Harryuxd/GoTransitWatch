//
//  LegalDocuments.swift
//  Go Transit-Tracker
//
//  In-app Privacy Policy and Terms & Support sheets, plus public website URLs
//  on gotransitwatch.ca for App Store Connect.
//

import SwiftUI

/// Public legal pages on the Transit Watch website.
enum LegalWebLinks {
    /// Root of the legal site (no trailing slash).
    static let baseURL = URL(string: "https://gotransitwatch.ca")!

    static var privacyPolicy: URL {
        baseURL.appendingPathComponent("legal/privacy")
    }

    static var termsAndSupport: URL {
        baseURL.appendingPathComponent("legal/terms")
    }
}

enum LegalDocument: String, Identifiable {
    case privacyPolicy
    case termsAndSupport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privacyPolicy:
            return String(localized: "Privacy Policy")
        case .termsAndSupport:
            return String(localized: "Terms & Support")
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
        usesWideShellLayout(horizontalSizeClass)
    }

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: document.title)

            ScrollView {
                HStack {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Last updated: November 2026")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.5))
                            .padding(.top, 4)

                        ForEach(document.sections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.heading)
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.black)
                                Text(Self.linkedBody(section.body))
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
        }
        .background(Color.white.ignoresSafeArea())
        .preferredColorScheme(.light)
    }

    /// Dark green link on the white page (about 7:1 contrast).
    private static let linkColor = Color(red: 0, green: 0.42, blue: 0.22)

    /// Turns the support address into a tappable, underlined mailto link.
    static func linkedBody(_ body: String) -> AttributedString {
        var text = AttributedString(body)
        let email = SupportMail.recipient
        var searchStart = text.startIndex
        while let range = text[searchStart...].range(of: email) {
            text[range].link = URL(string: "mailto:\(email)")
            text[range].foregroundColor = linkColor
            text[range].underlineStyle = .single
            searchStart = range.upperBound
        }
        return text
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
                    body: "\(AppBranding.displayName) helps you browse GO train and GO bus schedules, plan routes, track Union and UP Express departures, and follow your trip with Live Activities and widgets on iPhone, iPad, and CarPlay. We collect only the minimum information needed to provide those features and keep the app running reliably. We do not require an account to use the app."
                ),
                LegalSection(
                    heading: "What The App Accesses",
                    body: "• Location: Used only to show the GO stops closest to you, plan a trip from where you are, sort stations by distance, switch your departure station, or run a Commute Routine. Never tracked in the background without explicit user action.\n• Place search: When you type an address or place in Search, that text is sent to Apple Maps to find matches. When you plan a trip from your location or a place, the place and the GO stop are sent to Apple Maps to show the way between them. If you open Apple Maps, Google Maps or Waze from there, the start and end of that walk or drive are passed to the app you choose.\n• Calendar: Used only when you tap Add to Calendar for a scheduled trip.\n• Notifications & Live Activities: Used only when you create departure reminders, start train tracking, or set up a Commute Routine.\n• Subscription Status: Verified securely through Apple's StoreKit APIs to unlock GO transit watch Pro features."
                ),
                LegalSection(
                    heading: "Live Train Tracking & Live Activities",
                    body: "When you track a train, the app registers a single-use Apple push token for your Live Activity with our own update server (not a third-party ad or analytics network). That server checks Metrolinx's live schedule for your specific trip and sends Lock Screen / Dynamic Island / CarPlay updates while the app is closed. The token and trip details (stations, scheduled time) are used only to deliver that trip's updates, are never linked to your name or Apple ID, and are discarded once the trip ends or tracking stops."
                ),
                LegalSection(
                    heading: "Line & Station Alert Notifications",
                    body: "When you opt into line or station service alerts, the app sends an APNs device token, a random installation identifier, your selected line/station codes, and delivery fingerprints to our update server. These are used only to send matching service notifications while the app is closed and prevent duplicates. Disabling these alerts removes the active subscription when the app next connects. Subscription and delivery records expire after six months without an app refresh; no name, Apple ID, or device location is included."
                ),
                LegalSection(
                    heading: "Data Issue Reports",
                    body: "If you choose to report a data issue on a trip, the app sends the issues you selected, any notes you type, that trip's schedule, live status, platform and stop details, your app version, iOS version and device model, the app's diagnostics log, and any screenshots or photos you choose to attach to our update server, which forwards it to our private team Discord. The app only sees the photos you pick, and it shrinks and re-saves them so their location and camera details are removed before sending. We use reports only to investigate and fix transit data problems. Nothing is sent unless you tap send, and your name, email and location are not included. If you're offline when you send, the report stays on your device and goes out the next time you're connected."
                ),
                LegalSection(
                    heading: "Feature Requests Board",
                    body: "If you submit or upvote an idea on the in-app Feature Requests board, the request text and an anonymous, random device identifier (via Firebase Anonymous Authentication) are stored in our Firebase database so everyone can see and vote on open ideas. A copy of new requests is also sent to our private team Discord so we see feedback quickly. Don't include personal information in a request. Anything you type there is visible to other users of the app."
                ),
                LegalSection(
                    heading: "Product Analytics & Session Replay",
                    body: "Product analytics are on by default and can be turned off anytime with Share usage analytics in Settings. When on, the app sends named screen views and a small set of feature events (such as paywall views, selected plans, purchase outcomes, saved trips, train tracking, reminders, onboarding and search steps, and the line or bus route code involved) to PostHog, tied to a random installation identifier rather than your name or Apple ID.\n\nWe also record session replays tied to the same random identifier so we can find confusing screens and bugs. A replay is a series of screen captures plus where you tapped. It can show what's on screen in the app, such as lines, stations, times, your saved trips and your settings. Your searches, text fields, photos you attach, ads and the trip map are hidden, along with your distance from a station. The main map can appear, but your location dot isn't shown on it, and it's hidden after you centre it on yourself. If you sort stations by distance or let the app choose your nearest station, a replay can show that station or order. Replays do not capture text as it appears in fields you type in, photos, network requests, or console logs. Only a portion of sessions are recorded. We do not send your name, email, or precise location, and events never include stations or trip numbers. We don't use IP addresses to estimate your location. Analytics data is never used for advertising or cross-app tracking, and PostHog keeps it for up to one year. To request deletion of analytics data for your installation, email \(SupportMail.recipient)."
                ),
                LegalSection(
                    heading: "Sharing A Trip",
                    body: "When you share a trip, the app creates a link containing only public route details (stations, line, and time), never your location or identity. Opening that link, or sharing it on social apps that generate link previews, routes through our preview service so the recipient sees a rich card before tapping through to the app."
                ),
                LegalSection(
                    heading: "Advertising And Tracking",
                    body: "Free-tier riders see ads from Google AdMob. To serve and measure ads, Google's SDK collects the device's advertising identifier (only if you allow tracking), an app-specific device identifier, approximate location derived from IP address, ad interactions, and basic diagnostics. The app asks for permission with Apple's App Tracking Transparency prompt; if you decline, you still get ads, just not personalised ones, and every feature works the same. You can change this anytime in iOS Settings > Privacy & Security > Tracking. Pro riders never see ads and are never asked. We never sell, rent, or share personal data with data brokers."
                ),
                LegalSection(
                    heading: "Who We Share Data With",
                    body: "• Metrolinx Open Data: public schedule, live departure, and service alert requests (no personal data attached).\n• Apple: StoreKit purchase/subscription status and APNs delivery for notifications and Live Activities.\n• Firebase (Google): anonymous Feature Requests board storage only, as described above.\n• PostHog: product analytics and session replays as described above, only while Share usage analytics is on.\n• Our own servers (Vercel) and private team Discord: Live Activity updates, opted-in line/station alert notifications, and user-submitted data issue reports, as described above.\n• Google AdMob: ad delivery and measurement for free-tier riders, as described above.\nWe do not share data with data brokers."
                ),
                LegalSection(
                    heading: "Children's Privacy",
                    body: "\(AppBranding.displayName) is not directed at children under 13, and we do not knowingly collect personal information from children."
                ),
                LegalSection(
                    heading: "Your Controls",
                    body: "You can revoke location, calendar, or notification permissions at any time in iOS Settings. You can stop train tracking at any time, which ends push updates for that trip immediately. You can turn off product analytics and session replay with Share usage analytics in Settings. You can manage or cancel your GO transit watch Pro subscription in your Apple ID subscription settings."
                ),
                LegalSection(
                    heading: "Changes To This Policy",
                    body: "If we materially change how the app handles your data, we'll update this page and the \"Last updated\" date above, and reflect the change at gotransitwatch.ca/legal/privacy."
                ),
                LegalSection(
                    heading: "Contact & Support",
                    body: "For any questions regarding your data, privacy, or technical support, contact us directly at \(SupportMail.recipient)."
                ),
            ]
        case .termsAndSupport:
            return [
                LegalSection(
                    heading: "Service Terms",
                    body: "\(AppBranding.displayName) is an independent companion app for GO train and GO bus schedules, Find Route planning, Union Station and UP Express departures, the GO network map, trip sharing, and Live Activities, available on iPhone, iPad, and CarPlay. Transit schedules, platform information, fares, and service alerts come from Metrolinx Open Data and may change or be delayed without notice; always confirm departure details at the station before boarding."
                ),
                LegalSection(
                    heading: "GO transit watch Pro In-App Purchases",
                    body: "• Free Trial: The Yearly subscription starts with a free trial (currently 1 month) for Apple Accounts that haven't used one before. The trial becomes a paid Yearly subscription and your Apple Account is charged unless you cancel at least 24 hours before the trial ends.\n• Free Preview for Earlier Installs: Riders who installed before the free trial was introduced keep their app-managed 30-day preview (which we may extend). It needs no sign-up and never charges your Apple Account.\n• Included Pro Features: No ads, Union departures, saving trips to My Trips, picking any service date, auto-selecting the nearest station, live platform numbers, Home Screen and Lock Screen widgets, trip reminders and Live Activities, train tracking, Commute Routine, and custom app icons.\n• Monthly & Yearly Subscriptions: Auto-renewing subscriptions billed to your Apple Account at confirmation of purchase. Subscriptions renew automatically unless cancelled in iOS Settings at least 24 hours before the end of the current billing period.\n• Lifetime Purchase: A one-time non-consumable purchase unlocking all Pro features permanently with no recurring charges.\nCurrent pricing for Monthly, Yearly, and Lifetime options is always shown on the in-app paywall before you buy."
                ),
                LegalSection(
                    heading: "Free vs Pro",
                    body: "New riders can try every Pro feature with the Yearly plan's free trial; riders who installed before the trial keep their 30-day free preview. Without Pro, free riders can view full-day schedules on Routes and UP Express, explore the GO network map, check service alerts, and share trips at no cost. The free tier shows ads.\n\nGO transit watch Pro unlocks: no ads, trip planner and search, Union departures, saving trips to My Trips, picking any service date, auto-selecting the nearest station, live platform numbers, Home Screen and Lock Screen widgets, trip reminders and Live Activities, train tracking, Commute Routine, and custom app icons."
                ),
                LegalSection(
                    heading: "Feature Requests",
                    body: "The in-app Feature Requests board lets you suggest and upvote ideas anonymously. Submitting a request does not guarantee it will be built, and status labels (Under Review, Planned, In Progress, Completed) reflect our current plans, which can change."
                ),
                LegalSection(
                    heading: "Managing Billing & Refunds",
                    body: "You can restore purchases anytime via the in-app restore button and manage or cancel subscriptions in your Apple ID settings. All payments and refunds are handled directly by Apple under App Store terms."
                ),
                LegalSection(
                    heading: "Disclaimer",
                    body: "\(AppBranding.displayName) is not affiliated with, endorsed by, or operated by Metrolinx, GO Transit, UP Express, or any transit agency. Schedule and service data is provided \"as is\" from Metrolinx Open Data without warranty of accuracy, and we are not responsible for missed trains, fare disputes, or service disruptions."
                ),
                LegalSection(
                    heading: "Support & Feedback",
                    body: "For technical assistance, bug reports, or feature requests, reach out to \(SupportMail.recipient) from the in-app feedback button. Include your route, device model, and iOS version so we can assist promptly."
                ),
            ]
        }
    }
}
