import { useEffect, useMemo } from "react"

const LINES: Record<string, { name: string; color: string }> = {
    LW: { name: "Lakeshore West", color: "#98002E" },
    LE: { name: "Lakeshore East", color: "#EE3124" },
    KI: { name: "Kitchener", color: "#008652" },
    BR: { name: "Barrie", color: "#003768" },
    RH: { name: "Richmond Hill", color: "#0097A9" },
    ST: { name: "Stouffville", color: "#7C4D25" },
    MI: { name: "Milton", color: "#F58220" },
}

const TZ = "America/Toronto"

type Trip = {
    from: string
    to: string
    fromName: string
    toName: string
    depart: number
    arrive: number
    trip?: string
    line?: string
    mode: string
    lineName: string
    color: string
}

function parseTrip(search: string): Trip | null {
    const params = new URLSearchParams(search)
    const id = (value: string | null) =>
        !!value && /^[A-Za-z0-9_-]{1,32}$/.test(value)
    if (params.get("v") !== "1") return null
    const from = params.get("from")
    const to = params.get("to")
    if (!id(from) || !id(to) || from === to) return null
    const mode = params.get("mode")
    if (mode !== "train" && mode !== "bus") return null
    const depart = Number(params.get("depart"))
    const arrive = Number(params.get("arrive"))
    if (
        !Number.isSafeInteger(depart) ||
        !Number.isSafeInteger(arrive) ||
        arrive <= depart ||
        arrive - depart > 86400
    )
        return null
    const line = params.get("line") ?? undefined
    const lineMeta = line ? LINES[line] : undefined
    return {
        from: from!,
        to: to!,
        fromName: params.get("fromName")?.trim() || from!,
        toName: params.get("toName")?.trim() || to!,
        depart,
        arrive,
        trip: params.get("trip") ?? undefined,
        line,
        mode: mode!,
        lineName:
            lineMeta?.name ?? (mode === "bus" ? "GO Bus" : "GO Train"),
        color: lineMeta?.color ?? "#236B43",
    }
}

function formatTime(epoch: number) {
    return new Intl.DateTimeFormat("en-CA", {
        timeZone: TZ,
        hour: "numeric",
        minute: "2-digit",
        hour12: true,
    }).format(epoch * 1000)
}

function formatDay(epoch: number) {
    return new Intl.DateTimeFormat("en-CA", {
        timeZone: TZ,
        weekday: "short",
        month: "short",
        day: "numeric",
        year: "numeric",
    }).format(epoch * 1000)
}

function dateKey(epoch: number) {
    return new Intl.DateTimeFormat("en-CA", {
        timeZone: TZ,
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
    }).format(epoch * 1000)
}

function appURL(trip: Trip, routeOnly = false) {
    const base = routeOnly
        ? "gotransitwatch://route"
        : "gotransitwatch://shared-trip"
    const url = new URL(base)
    const params = new URLSearchParams(
        typeof window !== "undefined" ? window.location.search : ""
    )
    for (const [key, value] of params) {
        if (!routeOnly || key === "from" || key === "to") {
            url.searchParams.set(key, value)
        }
    }
    return url.href
}

function useTripPageMeta(trip: Trip | null) {
    useEffect(() => {
        if (!trip || typeof document === "undefined") return
        const title = `${trip.fromName} → ${trip.toName} · GO transit watch`
        document.title = title
        const description = `${trip.lineName} · ${formatDay(trip.depart)} · Departure ${formatTime(trip.depart)}`
        const setMeta = (property: string, content: string) => {
            let el = document.querySelector(
                `meta[property="${property}"]`
            ) as HTMLMetaElement | null
            if (!el) {
                el = document.createElement("meta")
                el.setAttribute("property", property)
                document.head.appendChild(el)
            }
            el.content = content
        }
        setMeta("og:title", title)
        setMeta("og:description", description)
        setMeta("og:url", window.location.href)
    }, [trip])
}

export default function TripSharePage() {
    const trip = useMemo(() => {
        if (typeof window === "undefined") return null
        return parseTrip(window.location.search)
    }, [])

    useTripPageMeta(trip)

    const now = Date.now() / 1000
    const past = trip ? now > trip.arrive : false

    if (!trip) {
        return (
            <div style={styles.page}>
                <main style={styles.main}>
                    <p style={styles.brand}>GO transit watch</p>
                    <h1 style={styles.invalidTitle}>This trip link isn’t valid.</h1>
                    <p style={styles.muted}>
                        Ask the sender to share the trip again.
                    </p>
                    <a href="/" style={styles.primary}>Go to GO transit watch</a>
                </main>
            </div>
        )
    }

    const overnight = dateKey(trip.depart) !== dateKey(trip.arrive)
    const statusHeading = past
        ? "This trip’s arrival time has passed"
        : "Shared schedule"
    const statusDetail = past
        ? "These are the shared trip times. Find another departure to plan your next trip."
        : "Times came from the sender’s share link. Open the app for live platform and delay updates before you travel."

    return (
        <div style={styles.page}>
            <header style={styles.header}>
                <a href="/" style={styles.brandLink}>
                    <span style={styles.brandMark} aria-hidden>GO</span>
                    GO transit watch
                </a>
                <span style={styles.headerNote}>A trip, shared with you</span>
            </header>
            <main style={styles.main}>
                <div style={styles.lineRow}>
                    <span
                        style={{
                            ...styles.lineSwatch,
                            background: trip.color,
                        }}
                    />
                    <span style={styles.lineLabel}>
                        {trip.lineName}
                        {trip.trip
                            ? ` · ${trip.mode === "bus" ? "Bus" : "Train"} ${trip.trip}`
                            : ""}
                    </span>
                </div>
                <p style={styles.date}>{formatDay(trip.depart)}</p>
                <h1 style={styles.title}>
                    <span>{trip.fromName}</span>
                    <span style={{ color: trip.color, fontSize: 32 }}>↓</span>
                    <span>{trip.toName}</span>
                </h1>
                <div style={styles.times}>
                    <div>
                        <span style={styles.label}>Departure</span>
                        <strong style={styles.timeStrong}>
                            {formatTime(trip.depart)}
                        </strong>
                    </div>
                    <span style={styles.arrow}>→</span>
                    <div>
                        <span style={styles.label}>Arrival</span>
                        <strong style={styles.timeStrong}>
                            {formatTime(trip.arrive)}
                        </strong>
                        {overnight ? (
                            <span style={styles.arrivalDay}>
                                {formatDay(trip.arrive)}
                            </span>
                        ) : null}
                    </div>
                </div>
                <p style={styles.timeNote}>
                    Times in Toronto · Trip details shared by the sender
                </p>
                <section style={{ ...styles.status, borderColor: trip.color }}>
                    <h2 style={styles.statusHeading}>{statusHeading}</h2>
                    <p style={styles.muted}>{statusDetail}</p>
                </section>
                <div style={styles.actions}>
                    <a href={appURL(trip, past)} style={styles.primary}>
                        {past
                            ? "Find another departure in the app"
                            : "Open trip in GO transit watch"}{" "}
                        ↗
                    </a>
                    <a
                        href="https://www.gotransit.com/en/plan-your-trip"
                        style={styles.secondary}
                    >
                        Plan with GO Transit ↗
                    </a>
                </div>
                <p style={styles.privacy}>
                    This shares a train or bus service, never someone’s
                    location.
                </p>
            </main>
            <footer style={styles.footer}>
                <a href="/">About GO transit watch</a>
                <a href="/legal/privacy">Privacy</a>
                <span>Independent app. Not affiliated with Metrolinx.</span>
            </footer>
        </div>
    )
}

const styles: Record<string, React.CSSProperties> = {
    page: {
        minHeight: "100vh",
        background: "#f6f7f3",
        color: "#20241f",
        fontFamily:
            '-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif',
    },
    header: {
        maxWidth: 1040,
        margin: "0 auto",
        padding: "32px 24px",
        display: "flex",
        alignItems: "center",
        justifyContent: "space-between",
        gap: 24,
        flexWrap: "wrap",
    },
    brandLink: {
        display: "inline-flex",
        alignItems: "center",
        gap: 12,
        textDecoration: "none",
        color: "inherit",
        fontWeight: 700,
        fontSize: 20,
    },
    brandMark: {
        width: 40,
        height: 40,
        borderRadius: 10,
        background: "#243e2c",
        color: "#fff",
        display: "inline-flex",
        alignItems: "center",
        justifyContent: "center",
        fontSize: 14,
        fontWeight: 800,
    },
    headerNote: { color: "#60675d", fontSize: 14 },
    main: {
        maxWidth: 720,
        margin: "0 auto",
        padding: "40px 24px 48px",
    },
    lineRow: { display: "flex", alignItems: "center", gap: 8 },
    lineSwatch: { width: 24, height: 6, borderRadius: 4 },
    lineLabel: { fontWeight: 650, fontSize: 16 },
    date: { color: "#60675d", margin: "16px 0 28px" },
    title: {
        fontSize: "clamp(32px, 6vw, 56px)",
        fontWeight: 600,
        letterSpacing: "-1.8px",
        lineHeight: 1.13,
        margin: "0 0 40px",
        display: "flex",
        flexDirection: "column",
        gap: 8,
    },
    times: {
        borderTop: "1px solid #d6dbd0",
        paddingTop: 24,
        display: "grid",
        gridTemplateColumns: "1fr 40px 1fr",
        gap: 16,
    },
    label: { fontSize: 14, color: "#60675d" },
    timeStrong: {
        fontSize: "clamp(26px, 4vw, 38px)",
        fontWeight: 500,
        letterSpacing: -1,
    },
    arrow: { alignSelf: "center", color: "#60675d" },
    arrivalDay: { fontSize: 13, color: "#60675d" },
    timeNote: {
        fontSize: 12,
        lineHeight: 1.6,
        color: "#60675d",
        margin: "20px 0 32px",
    },
    status: {
        borderLeft: "3px solid",
        paddingLeft: 20,
        marginBottom: 32,
    },
    statusHeading: { fontSize: 17, fontWeight: 600, margin: "0 0 8px" },
    muted: { fontSize: 14, lineHeight: 1.6, color: "#60675d", margin: "4px 0" },
    actions: {
        display: "flex",
        flexDirection: "column",
        gap: 16,
        alignItems: "flex-start",
    },
    primary: {
        display: "inline-flex",
        alignItems: "center",
        background: "#243e2c",
        color: "#fff",
        borderRadius: 12,
        minHeight: 52,
        padding: "16px 24px",
        textDecoration: "none",
        fontWeight: 600,
    },
    secondary: {
        fontSize: 14,
        textDecoration: "underline",
        color: "inherit",
    },
    privacy: { fontSize: 12, color: "#60675d", marginTop: 24 },
    footer: {
        maxWidth: 1040,
        margin: "32px auto 0",
        padding: "24px",
        borderTop: "1px solid #d6dbd0",
        display: "flex",
        flexWrap: "wrap",
        gap: "12px 24px",
        fontSize: 12,
        color: "#60675d",
    },
    brand: { fontWeight: 700, fontSize: 20 },
    invalidTitle: { fontSize: 28, fontWeight: 600 },
}
