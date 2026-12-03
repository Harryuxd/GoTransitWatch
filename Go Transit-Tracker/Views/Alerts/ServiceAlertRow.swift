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
            Text(LocalizedStringKey(title)).textCase(.uppercase)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
}

struct ServiceAlertRow: View {
    let alert: ServiceAlert
    var isUnread: Bool = false
    var style: ServiceAlertRowStyle = .full
    var showsDivider: Bool = true
    var showsUnreadIndicator: Bool = true
    var contentHorizontalPadding: CGFloat? = nil
    @State private var hasMoreChipContent = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: style == .banner ? 10 : 12) {
                if showsUnreadIndicator { unreadDot }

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
                            .foregroundStyle(ShellTheme.secondaryText)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, contentHorizontalPadding ?? horizontalPadding)
            .padding(.vertical, verticalPadding)

            if showsDivider {
                Rectangle()
                    .fill(Color.paper.opacity(0.08))
                    .frame(height: 1)
            }
        }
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
                    AlertChipPill(label: label, isDarkBackground: true)
                }
            }
        }
        // Keep capsule edges intact while the trailing mask feathers overflow.
        .scrollClipDisabled()
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1
        } action: { _, value in
            hasMoreChipContent = value
        }
        .mask {
            HStack(spacing: 0) {
                Rectangle().fill(.black)
                if hasMoreChipContent {
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 24)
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
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { ServiceAlertPushAckStore.acknowledge(alert) }
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lines = alert.affectedLines, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AFFECTED LINES")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(lines.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }, id: \.self) { lineName in
                                AlertChipPill(label: lineName, isDarkBackground: true)
                            }
                        }
                    }
                }
            }
            if let stops = alert.stops, !stops.isEmpty {
                let names = stops.compactMap { $0.name ?? $0.code }.joined(separator: ", ")
                if !names.isEmpty {
                    metadataRow(title: "Affected stops", value: names)
                }
            }
            if let start = ServiceAlert.formatAlertDateString(alert.startDate) {
                metadataRow(title: "Start", value: start)
            }
            if let end = ServiceAlert.formatAlertDateString(alert.endDate),
               end != ServiceAlert.formatAlertDateString(alert.startDate) {
                metadataRow(title: "End", value: end)
            }
            if let posted = ServiceAlert.formatAlertDisplayDate(alert.postedDate) {
                metadataRow(title: "Posted", value: posted)
            } else if !alert.relativeTimestamp.isEmpty {
                metadataRow(title: "Posted", value: alert.relativeTimestamp)
            }
            sourceSection
        }
        .padding(.horizontal, 20)
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SOURCE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
            if let url = URL(string: "https://www.gotransit.com/en/service-updates/service-updates") {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("Metrolinx Service Updates")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            } else {
                Text("Metrolinx")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.paper.opacity(0.78))
            }
        }
    }

    private func metadataRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: String.LocalizationValue(title)).uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.paper.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
