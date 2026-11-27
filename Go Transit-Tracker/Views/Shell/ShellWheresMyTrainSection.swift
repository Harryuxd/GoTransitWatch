//
//  ShellWheresMyTrainSection.swift
//  Go Transit-Tracker
//
//  Trip-detail “Where’s My Train?” layout:
//  title on sky/hero art (no dim overlay), train illustration, white body below
//  for status + map + stops.
//

import SwiftUI
import Combine

// MARK: - View

struct ShellWheresMyTrainSection<MapContent: View, StopsContent: View>: View {
    var mode: GoViewModel.ServiceMode = .train
    var showsRouteMap: Bool
    /// Plain-language status line (e.g. distance to boarding stop).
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
            return String(localized: "Where's My Bus?")
        case .train:
            return String(localized: "Where's My Train?")
        }
    }

    init(
        mode: GoViewModel.ServiceMode = .train,
        showsRouteMap: Bool = false,
        liveMapDetail: String? = nil,
        liveMapLastUpdated: Date? = nil,
        liveMapRefreshNote: String? = nil,
        mapHeight: CGFloat = 168,
        onExpandMap: (() -> Void)? = nil,
        @ViewBuilder mapContent: @escaping () -> MapContent = { EmptyView() },
        @ViewBuilder stopsContent: @escaping () -> StopsContent
    ) {
        self.mode = mode
        self.showsRouteMap = showsRouteMap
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

                if liveMapDetail != nil || liveMapLastUpdated != nil {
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

    private var wheresMyTrainLocationBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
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
        if seconds < 60 { return String(localized: "\(seconds)s ago") }
        let minutes = seconds / 60
        if minutes < 60 { return String(localized: "\(minutes) min ago") }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 { return String(localized: "\(hours)h ago") }
        return String(localized: "\(hours)h \(rem) min ago")
    }
}
