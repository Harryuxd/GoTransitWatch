//
//  ShellWheresMyTrainSection.swift
//  Go Transit-Tracker
//
//  Trip-detail “Where’s My Train?” — Flighty “Where’s My Plane?” layout:
//  title on sky/hero art (no dim overlay), train illustration, white body below
//  for status + map + stops.
//

import SwiftUI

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
    var liveContext: WheresMyTrainLiveContext?
    var showsRouteMap: Bool
    var liveMapCaption: String?
    /// Plain-language line under the caption (e.g. distance to boarding stop).
    var liveMapDetail: String?
    @ViewBuilder var mapContent: () -> MapContent
    @ViewBuilder var stopsContent: () -> StopsContent

    init(
        liveContext: WheresMyTrainLiveContext? = nil,
        showsRouteMap: Bool = false,
        liveMapCaption: String? = nil,
        liveMapDetail: String? = nil,
        @ViewBuilder mapContent: @escaping () -> MapContent = { EmptyView() },
        @ViewBuilder stopsContent: @escaping () -> StopsContent
    ) {
        self.liveContext = liveContext
        self.showsRouteMap = showsRouteMap
        self.liveMapCaption = liveMapCaption
        self.liveMapDetail = liveMapDetail
        self.mapContent = mapContent
        self.stopsContent = stopsContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                if let liveContext {
                    liveStatusRow(liveContext)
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

    private var wheresMyTrainMapBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if liveMapCaption != nil || liveMapDetail != nil {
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
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            mapContent()
                .frame(height: 168)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
