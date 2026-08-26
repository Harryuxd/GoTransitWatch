//
//  ServiceAlertRow.swift
//  Go Transit-Tracker
//
//  Citizen-style flat alert rows shared across Alerts, hub carousel, and Settings.
//  Bold headline, white affected-area chips, muted body, relative timestamp, lime unread dot.
//

import SwiftUI

enum ServiceAlertRowStyle {
    case full
    case compact
    case banner
}

struct AlertsSectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.45))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(Color.elevatedInk)
    }
}

struct ServiceAlertRow: View {
    let alert: ServiceAlert
    var isUnread: Bool = false
    var style: ServiceAlertRowStyle = .full
    var showsDivider: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: style == .banner ? 10 : 12) {
                unreadDot

                VStack(alignment: .leading, spacing: style == .banner ? 3 : 6) {
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: headlineSize, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .lineLimit(style == .banner ? 1 : 2)
                        .fixedSize(horizontal: false, vertical: true)

                    if style == .full, !alert.affectedChipLabels.isEmpty {
                        affectedChipRow
                    }

                    if !alert.previewBody.isEmpty {
                        Text(alert.previewBody)
                            .font(.system(size: bodySize))
                            .foregroundStyle(Color.paper.opacity(0.55))
                            .lineLimit(bodyLineLimit)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if style != .banner, !alert.relativeTimestamp.isEmpty {
                        Text(alert.relativeTimestamp)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.paper.opacity(0.38))
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)

            if showsDivider {
                Rectangle()
                    .fill(Color.paper.opacity(0.08))
                    .frame(height: 1)
            }
        }
        .background(Color.ink)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var unreadDot: some View {
        if isUnread {
            Circle()
                .fill(Color.lime)
                .frame(width: dotSize, height: dotSize)
                .padding(.top, style == .banner ? 6 : 5)
                .accessibilityLabel("Unread")
        } else if style != .banner {
            Color.clear
                .frame(width: dotSize, height: dotSize)
                .padding(.top, 5)
        }
    }

    private var affectedChipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(alert.affectedChipLabels, id: \.self) { label in
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.paper, in: Capsule())
                }
            }
        }
    }

    private var headlineSize: CGFloat {
        switch style {
        case .full: return 15
        case .compact: return 14
        case .banner: return 15
        }
    }

    private var bodySize: CGFloat {
        switch style {
        case .full: return 14
        case .compact: return 13
        case .banner: return 12
        }
    }

    private var bodyLineLimit: Int {
        switch style {
        case .full: return 3
        case .compact: return 2
        case .banner: return 1
        }
    }

    private var horizontalPadding: CGFloat {
        switch style {
        case .full: return 20
        case .compact: return 16
        case .banner: return 0
        }
    }

    private var verticalPadding: CGFloat {
        switch style {
        case .full: return 16
        case .compact: return 12
        case .banner: return 4
        }
    }

    private var dotSize: CGFloat {
        style == .compact ? 7 : 8
    }

    private var accessibilityLabel: String {
        var parts = [alert.alertTitle ?? "Service alert"]
        if isUnread { parts.append("Unread") }
        if !alert.affectedChipLabels.isEmpty {
            parts.append(alert.affectedChipLabels.joined(separator: ", "))
        }
        if !alert.previewBody.isEmpty { parts.append(alert.previewBody) }
        if !alert.relativeTimestamp.isEmpty { parts.append(alert.relativeTimestamp) }
        return parts.joined(separator: ". ")
    }
}

struct ServiceAlertDetailSheet: View {
    let alert: ServiceAlert

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ServiceAlertRow(
                        alert: alert,
                        isUnread: false,
                        style: .full,
                        showsDivider: false
                    )

                    if let detail = alert.alertDescription, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.paper.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 20)
                    }

                    metadataSection
                }
                .padding(.bottom, 24)
            }
            .background(Color.ink)
            .navigationTitle("Alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.ink, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lines = alert.affectedLines, !lines.isEmpty {
                metadataRow(title: "Affected lines", value: lines)
            }
            if let stops = alert.stops, !stops.isEmpty {
                let names = stops.compactMap { $0.name ?? $0.code }.joined(separator: ", ")
                if !names.isEmpty {
                    metadataRow(title: "Affected stops", value: names)
                }
            }
            if let start = alert.startDate, !start.isEmpty {
                metadataRow(title: "Start", value: start)
            }
            if let end = alert.endDate, !end.isEmpty, end != alert.startDate {
                metadataRow(title: "End", value: end)
            }
            if !alert.relativeTimestamp.isEmpty {
                metadataRow(title: "Posted", value: alert.relativeTimestamp)
            }
            metadataRow(title: "Source", value: "Metrolinx")
        }
        .padding(.horizontal, 20)
    }

    private func metadataRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.paper.opacity(0.38))
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.paper.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
