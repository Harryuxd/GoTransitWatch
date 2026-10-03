//
//  ShellWheresMyTrainSection.swift
//  Go Transit-Tracker
//
//  Trip-detail “Where’s My Train?” — Flighty “Where’s My Plane?” layout:
//  title on sky/hero art (no dim overlay), train illustration, white body below
//  for status + map + stops.
//

import SwiftUI
import Combine

// MARK: - Live glance badge

struct WheresMyTrainLiveContext {
    let statusTitle: String
    let pillBackground: Color
}

enum WheresMyTrainBuilder {
    static func liveContext(
        train: ActiveTrain?,
        tripStatus: DepartureStatus,
        tripStatusDetail: String?
    ) -> WheresMyTrainLiveContext? {
        guard let train, hasLocationContext(train) else { return nil }
        let (title, background) = statusBadge(tripStatus: tripStatus, detail: tripStatusDetail)
        return WheresMyTrainLiveContext(statusTitle: title, pillBackground: background)
    }

    private static func hasLocationContext(_ train: ActiveTrain) -> Bool {
        let codes = [
            train.atStationCode,
            train.prevStopCode,
            train.nextStopCode,
            train.firstStopCode,
            train.originCode
        ]
        if codes.contains(where: { !($0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }) {
            return true
        }
        if let lat = train.latitude, let lon = train.longitude,
           abs(lat) > 0.01, abs(lon) > 0.01 {
            return true
        }
        return false
    }

    private static func statusBadge(tripStatus: DepartureStatus, detail: String?) -> (String, Color) {
        switch tripStatus {
        case .delayed:
            if let detail = delayBadgeDetail(detail) {
                return ("Delayed \(detail)", ShellTheme.late)
            }
            return ("Delayed", ShellTheme.late)
        case .cancelled:
            return ("Cancelled", ShellTheme.late)
        case .early:
            if let detail = delayBadgeDetail(detail) {
                return ("Early \(detail)", ShellTheme.onTime)
            }
            return ("Early", ShellTheme.onTime)
        case .departed:
            return ("En route", ShellTheme.onTime)
        default:
            return ("On time", ShellTheme.onTime)
        }
    }

    private static func delayBadgeDetail(_ detail: String?) -> String? {
        let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - View

struct ShellWheresMyTrainSection<MapContent: View, StopsContent: View>: View {
    var mode: GoViewModel.ServiceMode = .train
    var liveContext: WheresMyTrainLiveContext?
    var showsRouteMap: Bool
    var liveMapCaption: String?
    /// Plain-language line under the caption (e.g. distance to boarding stop).
    var liveMapDetail: String?
    var liveMapLastUpdated: Date?
    /// Shown beside relative time, e.g. "every 15 sec".
    var liveMapRefreshNote: String?
    var mapHeight: CGFloat = 168
    var onExpandMap: (() -> Void)?
    @ViewBuilder var mapContent: () -> MapContent
    @ViewBuilder var stopsContent: () -> StopsContent
    
    private var sectionTitle: String {
        switch mode {
        case .bus:
            return "Where's My Bus?"
        case .train:
            return "Where's My Train?"
        default:
            return "Where's My Trip?"
        }
    }

    init(
        mode: GoViewModel.ServiceMode = .train,
        liveContext: WheresMyTrainLiveContext? = nil,
        showsRouteMap: Bool = false,
        liveMapCaption: String? = nil,
        liveMapDetail: String? = nil,
        liveMapLastUpdated: Date? = nil,
        liveMapRefreshNote: String? = nil,
        mapHeight: CGFloat = 168,
        onExpandMap: (() -> Void)? = nil,
        @ViewBuilder mapContent: @escaping () -> MapContent = { EmptyView() },
        @ViewBuilder stopsContent: @escaping () -> StopsContent
    ) {
        self.mode = mode
        self.liveContext = liveContext
        self.showsRouteMap = showsRouteMap
        self.liveMapCaption = liveMapCaption
        self.liveMapDetail = liveMapDetail
        self.liveMapLastUpdated = liveMapLastUpdated
        self.liveMapRefreshNote = liveMapRefreshNote
        self.mapHeight = mapHeight
        self.onExpandMap = onExpandMap
        self.mapContent = mapContent
        self.stopsContent = stopsContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(sectionTitle)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)

                if let liveContext {
                    liveStatusRow(liveContext)
                }

                if liveMapCaption != nil || liveMapDetail != nil || liveMapLastUpdated != nil {
                    wheresMyTrainLocationBlock
                }

                if showsRouteMap {
                    wheresMyTrainMapBlock
                }

                stopsContent()
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.cardBackground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
    }

    private func liveStatusRow(_ context: WheresMyTrainLiveContext) -> some View {
        HStack(spacing: 6) {
            Image(systemName: statusIconName(for: context.statusTitle))
                .font(.system(size: 12, weight: .bold))
            Text(context.statusTitle)
                .font(.system(size: 12, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(context.pillBackground, in: Capsule())
        .accessibilityLabel(context.statusTitle)
    }

    private func statusIconName(for title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("delay") || lower.contains("cancel") {
            return "exclamationmark.circle.fill"
        }
        return "checkmark.circle.fill"
    }

    private var wheresMyTrainLocationBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let liveMapCaption {
                HStack(spacing: 4) {
                    Circle().fill(ShellTheme.onTime).frame(width: 6, height: 6)
                    Text(liveMapCaption)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.onTime)
                }
            }
            if let liveMapDetail {
                Text(liveMapDetail)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let liveMapLastUpdated {
                HStack(spacing: 0) {
                    ShellRelativeUpdatedLabel(updated: liveMapLastUpdated)
                    if let liveMapRefreshNote {
                        Text(" · \(liveMapRefreshNote)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                }
            }
        }
    }

    private var wheresMyTrainMapBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                mapContent()
                    .frame(height: mapHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if let onExpandMap {
                    Button(action: onExpandMap) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(width: 34, height: 34)
                            .background(ShellTheme.sheetBackground.opacity(0.92), in: Circle())
                            .overlay { Circle().stroke(ShellTheme.cardBorder, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .accessibilityLabel("Expand map")
                }
            }
        }
    }
}

// MARK: - Relative “Updated … ago” (shared with Home refresh rows)

struct ShellRelativeUpdatedLabel: View {
    let updated: Date
    @State private var now = Date()

    var body: some View {
        Text("Updated \(relativeUpdatedText(from: updated, now: now))")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(ShellTheme.tertiaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { tick in
                now = tick
            }
    }

    private func relativeUpdatedText(from updated: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return "\(hours)h ago" }
        return "\(hours)h \(rem)m ago"
    }
}
