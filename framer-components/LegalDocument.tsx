import { addPropertyControls, ControlType } from "framer"

type DocumentKind = "privacy" | "terms"

const sections: Record<
    DocumentKind,
    { title: string; tag: string; updated: string; blocks: { heading: string; body: string }[] }
> = {
    privacy: {
        title: "Privacy Policy",
        tag: "Legal",
        updated: "Last updated: September 2026",
        blocks: [
            {
                heading: "Overview",
                body:
                    "GO transit watch helps you browse GO Transit schedules, map routes, Union departures, widgets, and trip reminders. We collect only the minimum information needed to provide those features.",
            },
            {
                heading: "What the app accesses",
                body:
                    "Location — only when you enable nearby station sorting or automatic departure-station suggestions.\n\nCalendar — only when you tap Add to Calendar for a trip.\n\nNotifications & Live Activities — only when you create departure reminders or pin active train tracking.\n\nSubscription status — verified through Apple’s StoreKit APIs to unlock GO transit watch Pro features.",
            },
            {
                heading: "Zero advertising & zero tracking",
                body:
                    "The app contains no third-party advertising SDKs, does not show an App Tracking Transparency prompt, and does not sell personal data to data brokers or marketing networks.",
            },
            {
                heading: "Data sharing",
                body:
                    "Transit requests go to Metrolinx Open Data services for schedules, live positions, and service updates. Subscription purchases are handled by Apple. Support email is sent only when you choose to contact support.",
            },
            {
                heading: "Your controls",
                body:
                    "You can revoke location, calendar, and notification permissions in iOS Settings. Manage or cancel GO transit watch Pro in your Apple ID subscription settings.",
            },
            {
                heading: "Contact",
                body: "Questions about privacy or support: harryux@outlook.com",
            },
        ],
    },
    terms: {
        title: "Terms & Support",
        tag: "Legal",
        updated: "Last updated: September 2026",
        blocks: [
            {
                heading: "Service terms",
                body:
                    "GO transit watch is an independent companion for live schedules, Union departures, widgets, and commute notifications. Platform information and delays depend on Metrolinx Open Data and are provided as-is without guarantee.",
            },
            {
                heading: "GO transit watch Pro",
                body:
                    "Pro includes live platform numbers, Dynamic Island Live Activities, Home Screen widgets, and unlimited train tracking.\n\nYearly subscriptions renew through the App Store unless cancelled at least 24 hours before the period ends.\n\nLifetime purchase is a one-time non-consumable unlocking Pro permanently.",
            },
            {
                heading: "Billing & refunds",
                body:
                    "Restore purchases in-app anytime. Payments and refunds are handled by Apple under App Store terms.",
            },
            {
                heading: "Support",
                body:
                    "Technical help, bugs, or feature requests: harryux@outlook.com — include your route, device, and iOS version when you can.",
            },
        ],
    },
}

export default function LegalDocument(props: { document: DocumentKind }) {
    const doc = sections[props.document]
    return (
        <div style={styles.wrap}>
            <div style={styles.inner}>
                <span style={styles.tag}>{doc.tag}</span>
                <h1 style={styles.title}>{doc.title}</h1>
                <p style={styles.updated}>{doc.updated}</p>
                <div style={styles.card}>
                    {doc.blocks.map((block) => (
                        <section key={block.heading} style={styles.section}>
                            <h2 style={styles.heading}>{block.heading}</h2>
                            <p style={styles.body}>{block.body}</p>
                        </section>
                    ))}
                </div>
                <p style={styles.footerNote}>
                    Independent app. Not affiliated with Metrolinx.
                </p>
            </div>
        </div>
    )
}

const styles: Record<string, React.CSSProperties> = {
    wrap: {
        width: "100%",
        padding: "48px 24px 80px",
        fontFamily: "Inter, system-ui, sans-serif",
        color: "#0f0f0f",
        background: "transparent",
    },
    inner: { maxWidth: 800, margin: "0 auto" },
    tag: {
        fontSize: 12,
        fontWeight: 600,
        letterSpacing: 0.6,
        textTransform: "uppercase",
        opacity: 0.55,
    },
    title: {
        fontSize: "clamp(36px, 5vw, 48px)",
        fontWeight: 700,
        letterSpacing: -1.2,
        margin: "12px 0 8px",
    },
    updated: { opacity: 0.55, marginBottom: 28, fontSize: 14 },
    card: {
        background: "rgba(255,255,255,0.72)",
        border: "1px solid rgba(0,0,0,0.08)",
        borderRadius: 24,
        padding: "clamp(24px, 4vw, 40px)",
        display: "flex",
        flexDirection: "column",
        gap: 28,
        backdropFilter: "blur(12px)",
    },
    section: { display: "flex", flexDirection: "column", gap: 10 },
    heading: { fontSize: 20, fontWeight: 700, margin: 0 },
    body: {
        margin: 0,
        fontSize: 16,
        lineHeight: 1.75,
        opacity: 0.78,
        whiteSpace: "pre-line",
    },
    footerNote: { marginTop: 24, fontSize: 13, opacity: 0.5 },
}

addPropertyControls(LegalDocument, {
    document: {
        type: ControlType.Enum,
        title: "Document",
        options: ["privacy", "terms"],
        optionTitles: ["Privacy Policy", "Terms & Support"],
        defaultValue: "privacy",
    },
})
