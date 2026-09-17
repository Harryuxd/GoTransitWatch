//
//  TripContextAlertsSection.swift
//  Go Transit-Tracker
//
//  Service alerts for the trip’s line / corridor on trip detail (V2 + V1).
//

import SwiftUI

enum TripContextAlertsAppearance {
    case shellLight
    case classicDark
}

/// Section = labelled card list; banner = compact Flighty-style yellow strip that
/// expands inline to reveal every relevant alert.
enum TripContextAlertsLayout {
    case section
    case banner
}

struct TripContextAlertsSection: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let refreshTrigger: UUID
    var loadWhenReady: Bool = true
    var appearance: TripContextAlertsAppearance = .shellLight
    var layout: TripContextAlertsLayout = .section

    @StateObject private var alertsViewModel = AlertsViewModel()
    @State private var selectedAlert: ServiceAlert?
    @State private var didLoadOnce = false
    @State private var isBannerExpanded = false

    /// Flighty-style alert strip — full-bleed, top/bottom hairlines only.
    private let bannerAccent = Color(hex: "#E6960A")
    private let bannerFill = Color(hex: "#E6960A").opacity(0.07)
    private let bannerBorder = Color(hex: "#E6960A").opacity(0.16)
    /// Darker amber for title + body (same color for both).
    private let bannerText = Color(hex: "#8A5C12")

    private var alertsTaskID: String {
        refreshTrigger.uuidString
    }

    private var lineName: String {
        GOLine.find(code: trip.lineCode)?.name ?? trip.lineName ?? "this line"
    }

    private var relevantAlerts: [ServiceAlert] {
        alertsViewModel.sortedAlerts.filter { alert in
            alert.applies(to: trip, from: from, to: to)
        }
    }

    var body: some View {
        Group {
            switch layout {
            case .section:
                if !didLoadOnce || (alertsViewModel.isLoading && alertsViewModel.allAlerts.isEmpty) {
                    loadingBlock
                } else if !relevantAlerts.isEmpty {
                    content
                }
            case .banner:
                // No skeleton — show as soon as we have trip-matched alerts (including
                // device cache from AlertsViewModel.init). Don't gate on didLoadOnce;
                // a cancelled .task used to leave that flag false and hide valid matches.
                if !relevantAlerts.isEmpty {
                    bannerContent
                        .padding(.bottom, 18)
                }
            }
        }
        .task(id: alertsTaskID) {
            if layout == .section {
                guard loadWhenReady else { return }
            }
            await alertsViewModel.loadAlerts(forceRefresh: didLoadOnce)
            guard !Task.isCancelled else { return }
            didLoadOnce = true
        }
        .sheet(item: $selectedAlert) { alert in
            switch appearance {
            case .shellLight:
                ShellAlertDetailSheet(alert: alert)
                    .fontDesign(.rounded)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
                    .presentationBackground(ShellTheme.sheetBackground)
                    .presentationCornerRadius(ShellTheme.sheetCornerRadius)
            case .classicDark:
                ServiceAlertDetailSheet(alert: alert)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var loadingBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader
            TripDetailLoadingSkeleton(label: "Checking service alerts")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader

            VStack(spacing: 0) {
                ForEach(Array(relevantAlerts.enumerated()), id: \.element.id) { index, alert in
                    Button {
                        selectedAlert = alert
                    } label: {
                        switch appearance {
                        case .shellLight:
                            shellAlertRow(alert, showsDivider: index < relevantAlerts.count - 1)
                        case .classicDark:
                            ServiceAlertRow(
                                alert: alert,
                                style: .compact,
                                showsDivider: index < relevantAlerts.count - 1
                            )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(cardBorder, lineWidth: 1)
            }
        }
    }

    // MARK: - Banner (Flighty-style yellow strip)

    private var bannerContent: some View {
        VStack(spacing: 0) {
            Button {
                if relevantAlerts.count > 1 {
                    withAnimation(.easeInOut(duration: 0.22)) { isBannerExpanded.toggle() }
                } else if let first = relevantAlerts.first {
                    selectedAlert = first
                }
            } label: {
                bannerHeaderRow
            }
            .buttonStyle(.plain)

            if isBannerExpanded {
                Rectangle()
                    .fill(bannerBorder)
                    .frame(height: 0.5)

                ForEach(Array(relevantAlerts.enumerated()), id: \.element.id) { index, alert in
                    Button {
                        selectedAlert = alert
                    } label: {
                        bannerAlertRow(alert, showsDivider: index < relevantAlerts.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(bannerFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(bannerBorder)
                .frame(height: 0.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(bannerBorder)
                .frame(height: 0.5)
        }
    }

    private var bannerHeaderRow: some View {
        let primary = relevantAlerts.first
        let extraCount = max(relevantAlerts.count - 1, 0)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(bannerAccent)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                Text(primary?.alertTitle ?? "Service alert")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(bannerText)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)

                if let body = primary?.previewBody, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 15))
                        .foregroundStyle(bannerText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                if extraCount > 0 {
                    Text(isBannerExpanded ? "Show less" : "+\(extraCount) more alert\(extraCount == 1 ? "" : "s")")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(bannerText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: relevantAlerts.count > 1 ? (isBannerExpanded ? "chevron.up" : "chevron.down") : "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(bannerText.opacity(0.55))
                .padding(.top, 3)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func bannerAlertRow(_ alert: ServiceAlert, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(bannerAccent)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(bannerText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !alert.previewBody.isEmpty {
                        Text(alert.previewBody)
                            .font(.system(size: 15))
                            .foregroundStyle(bannerText)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }

                    if !alert.relativeTimestamp.isEmpty {
                        Text(alert.relativeTimestamp)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(bannerText.opacity(0.65))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(bannerText.opacity(0.55))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            if showsDivider {
                Rectangle()
                    .fill(bannerBorder)
                    .frame(height: 0.5)
                    .padding(.leading, 46)
            }
        }
    }

    private var sectionHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("SERVICE ALERTS")
                .font(.system(size: 12, weight: .semibold))
                .tracking(appearance == .shellLight ? ShellTheme.sectionLabelTracking : 1.2)
                .foregroundStyle(tertiaryText)
            Text("Affecting \(lineName)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shellAlertRow(_ alert: ServiceAlert, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: "#FFB020"))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !alert.previewBody.isEmpty {
                        Text(alert.previewBody)
                            .font(.system(size: 14))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if !alert.relativeTimestamp.isEmpty {
                        Text(alert.relativeTimestamp)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)

            if showsDivider {
                Rectangle()
                    .fill(ShellTheme.cardBorder)
                    .frame(height: 0.5)
                    .padding(.leading, 38)
            }
        }
    }

    private var primaryText: Color {
        appearance == .shellLight ? ShellTheme.primaryText : Color.paper
    }

    private var secondaryText: Color {
        appearance == .shellLight ? ShellTheme.secondaryText : Color.paper.opacity(0.55)
    }

    private var tertiaryText: Color {
        appearance == .shellLight ? ShellTheme.tertiaryText : Color.paper.opacity(0.45)
    }

    private var cardBackground: Color {
        appearance == .shellLight ? ShellTheme.sheetSecondaryBackground : Color.elevatedInk
    }

    private var cardBorder: Color {
        appearance == .shellLight ? ShellTheme.cardBorder : Color.paper.opacity(0.08)
    }
}
