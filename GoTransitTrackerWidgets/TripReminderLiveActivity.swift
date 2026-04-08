import ActivityKit
import WidgetKit
import SwiftUI
import OSLog
import UIKit

private let liveActivityLogger = Logger(subsystem: "com.harryuxd.gotransittracker.GoTransitTrackerWidgets", category: "LiveActivity")

private func liveActivityOriginName(for routeLabel: String) -> String {
    routeLabel.components(separatedBy: " → ").first ?? routeLabel
}

struct TripReminderLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripReminderActivityAttributes.self) { context in
            TripReminderLiveActivityView(state: context.state)
                .activityBackgroundTint(Color(hex: GOLine.find(code: context.state.lineCode)?.color ?? "#00853F"))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveActivityTrainImage(width: 44, height: 25)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .center, spacing: 4) {
                        Text("Next train from \(liveActivityOriginName(for: context.state.routeLabel))")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(context.state.departureDate, style: .timer)
                            .font(.system(size: 18, weight: .black, design: .rounded))
                    }
                    .foregroundStyle(.white)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(liveActivityPlatformText(context.state.platformText))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(context.state.platformText == nil ? 0.58 : 1))
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(statusText(for: context.state))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                        Spacer()
                        Text(context.state.lineName)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                    }
                    .foregroundStyle(.white.opacity(0.84))
                }
            } compactLeading: {
                VStack(alignment: .leading, spacing: -1) {
                    Text("Departing")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                    Text(compactRouteLabel(for: context.state))
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            } compactTrailing: {
                Text(context.state.departureDate, style: .timer)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            } minimal: {
                LiveActivityTrainImage(width: 25, height: 14)
            }
        }
    }

    private func statusText(for state: TripReminderActivityAttributes.ContentState) -> String {
        if let detail = state.statusDetail, !detail.isEmpty {
            return "\(state.statusLabel) \(detail)"
        }
        return state.statusLabel
    }

    private func compactRouteLabel(for state: TripReminderActivityAttributes.ContentState) -> String {
        let route = state.routeLabel.replacingOccurrences(of: " → ", with: " > ")
        return if let platformText = state.platformText, !platformText.isEmpty {
            "\(route) (\(platformText))"
        } else {
            "\(route) (Platform --)"
        }
    }
}

private struct TripReminderLiveActivityView: View {
    let state: TripReminderActivityAttributes.ContentState

    private var gradientAccent: Color {
        Color(hex: GOLine.find(code: state.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                        Text("Next train from \(liveActivityOriginName(for: state.routeLabel))")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(state.routeLabel)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    Text(statusText)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }

                HStack(alignment: .lastTextBaseline, spacing: 10) {
                    Text(state.departureDate, style: .timer)
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }

                Text(clockTimeText(for: state.departureDate))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.68))
            }

            Spacer(minLength: 0)
            VStack(spacing: 6) {
                LiveActivityTrainImage(height: 60)
                Text(liveActivityPlatformText(state.platformText))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(state.platformText == nil ? 0.58 : 1))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(state.platformText == nil ? 0.4 : 0.65), lineWidth: 1)
                    )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color.black, gradientAccent],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var statusText: String {
        if let detail = state.statusDetail, !detail.isEmpty {
            return "\(state.statusLabel) \(detail)"
        }
        return state.statusLabel
    }

    private func clockTimeText(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }
}

private func liveActivityPlatformText(_ platformText: String?) -> String {
    if let platformText, !platformText.isEmpty {
        return platformText
    }
    return "Platform --"
}

private struct LiveActivityTrainImage: View {
    let width: CGFloat?
    let height: CGFloat

    init(width: CGFloat? = 96, height: CGFloat = 54) {
        self.width = width
        self.height = height
    }

    var body: some View {
        Image("Gotrain3d")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: width, maxHeight: height)
    }
}
