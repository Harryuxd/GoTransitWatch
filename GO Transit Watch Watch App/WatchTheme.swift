import SwiftUI

/// Watch-side design tokens. Mirrors the iPhone app's dark canvas + lime accent (see `.ux/DESIGN-SYSTEM.md`)
/// using literals so the watch target does not need to copy the iOS color assets.
enum WatchTheme {
    /// `ThemeAccent` dark value (#B6DC79).
    static let accent = Color(red: 0.714, green: 0.863, blue: 0.475)
    /// `StatusLate` (#D24539).
    static let late = Color(red: 0.824, green: 0.271, blue: 0.224)

    static func lineColor(_ code: String?) -> Color {
        guard let code, let line = GOLine.find(code: code) else { return .gray }
        return Color(hex: line.color)
    }

    static func statusColor(_ status: DepartureStatus) -> Color {
        switch status {
        case .onTime, .early, .boarding, .scheduled: return accent
        case .delayed: return .orange
        case .cancelled: return late
        case .departed, .trackingUnavailable: return .gray
        }
    }

    static func statusText(_ status: DepartureStatus, detail: String?) -> String {
        if status == .delayed, let detail { return "Delayed \(detail)" }
        return status.label
    }
}

/// Compact colored chip carrying the line code (e.g. KI), the way the iPhone app badges lines.
struct WatchLineChip: View {
    let code: String?

    var body: some View {
        Text(code ?? "GO")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(WatchTheme.lineColor(code), in: Capsule())
            .accessibilityHidden(true)
    }
}
