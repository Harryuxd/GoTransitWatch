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

/// Section = labelled card list; banner = compact yellow strip that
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
    /// Deep link from a digest service-alert notification — expand the banner on open.
    var requestExpandBanner: Bool = false
    /// Extra trailing room for the banner's header row, so its text and chevron
    /// stop short of iPhone Duo's status column while the band stays full width.
    var bannerTrailingInset: CGFloat = 0

    @ObservedObject private var alertsViewModel = AlertsFeed.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedAlert: ServiceAlert?
    @State private var isBannerExpanded = false

    /// Pre-bucketed by line/stop/trip at launch — O(candidates) not O(all alerts).
    private var tripRelevantAlerts: [ServiceAlert] {
        AlertsFeed.tripAlerts(for: trip, from: from, to: to)
    }

    private var bannerAccent: Color {
        Color("StatusWarningIcon")
    }

    private var bannerFill: Color {
        colorScheme == .dark
            ? Color("AlertAmber").opacity(0.22)
            : Color("AlertAmber").opacity(0.07)
    }

    private var bannerBorder: Color {
        colorScheme == .dark
            ? Color("StatusWarning").opacity(0.35)
            : Color("AlertAmber").opacity(0.16)
    }

    /// Title + body — brighter in dark mode for contrast on the amber strip.
    private var bannerText: Color {
        colorScheme == .dark ? Color("AlertTextLight") : Color("AlertTextDark")
    }

    private var tripCorrelationID: String {
        "\(trip.tripNumber ?? trip.id)|\(trip.lineCode ?? "")|\(from.stopCode)|\(to.stopCode)"
    }

    private var lineName: String {
        GOLine.find(code: trip.lineCode)?.name ?? trip.lineName ?? String(localized: "this line")
    }

    var body: some View {
        Group {
            switch layout {
            case .section:
                if alertsViewModel.isLoading && alertsViewModel.allAlerts.isEmpty {
                    loadingBlock
                } else if !tripRelevantAlerts.isEmpty {
                    content
                }
            case .banner:
                if !tripRelevantAlerts.isEmpty {
                    bannerContent
                        .transaction { $0.animation = nil }
                }
            }
        }
        .task(id: tripCorrelationID) {
            if layout == .section {
                guard loadWhenReady else { return }
                await AlertsFeed.ensureLoaded(forceRefresh: false)
                return
            }
            // Banner: show indexed matches from memory/disk immediately; refresh in background.
            Task(priority: .utility) {
                await AlertsFeed.ensureLoaded(forceRefresh: false)
            }
        }
        .onAppear {
            if requestExpandBanner, layout == .banner, tripRelevantAlerts.count > 1 {
                isBannerExpanded = true
            }
        }
        .onChange(of: refreshTrigger) { _, _ in
            Task { await AlertsFeed.ensureLoaded(forceRefresh: true) }
        }
#if DEBUG
        .onChange(of: tripRelevantAlerts.count) { _, count in
            print(
                "[TripContextAlerts] trip=\(trip.tripNumber ?? "?") \(from.stopCode)->\(to.stopCode) " +
                "line=\(trip.lineCode ?? "?") matches=\(count) feed=\(alertsViewModel.sortedAlerts.count)"
            )
        }
#endif
        .shellSheet(item: $selectedAlert) { alert in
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
                ForEach(Array(tripRelevantAlerts.enumerated()), id: \.element.id) { index, alert in
                    Button {
                        acknowledgeAndPresent(alert)
                    } label: {
                        switch appearance {
                        case .shellLight:
                            shellAlertRow(alert, showsDivider: index < tripRelevantAlerts.count - 1)
                        case .classicDark:
                            ServiceAlertRow(
                                alert: alert,
                                style: .compact,
                                showsDivider: index < tripRelevantAlerts.count - 1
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

    // MARK: - Banner (yellow strip)

    private var bannerContent: some View {
        VStack(spacing: 0) {
            Button {
                if tripRelevantAlerts.count > 1 {
                    withAnimation(.easeInOut(duration: 0.22)) { isBannerExpanded.toggle() }
                } else if let first = tripRelevantAlerts.first {
                    acknowledgeAndPresent(first)
                }
            } label: {
                bannerHeaderRow
            }
            .buttonStyle(.plain)

            if isBannerExpanded {
                Rectangle()
                    .fill(bannerBorder)
                    .frame(height: 0.5)

                ForEach(Array(tripRelevantAlerts.enumerated()), id: \.element.id) { index, alert in
                    Button {
                        acknowledgeAndPresent(alert)
                    } label: {
                        bannerAlertRow(alert, showsDivider: index < tripRelevantAlerts.count - 1)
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
        let primary = tripRelevantAlerts.first
        let extraCount = max(tripRelevantAlerts.count - 1, 0)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(bannerAccent)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 4) {
                // Expanded, every alert is listed below, so the header summarises
                // instead of repeating the first one.
                Text(isBannerExpanded
                    ? String(localized: "\(tripRelevantAlerts.count) service alerts may affect this trip")
                    : (primary?.alertTitle ?? "Service alert"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(bannerText)
                    .lineLimit(isBannerExpanded ? 2 : 1)
                    .multilineTextAlignment(.leading)

                if !isBannerExpanded, let body = primary?.previewBody, !body.isEmpty {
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

            Image(systemName: tripRelevantAlerts.count > 1 ? (isBannerExpanded ? "chevron.up" : "chevron.down") : "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(bannerText.opacity(0.55))
                .padding(.top, 3)
        }
        .padding(.leading, ShellTheme.horizontalPadding)
        .padding(.trailing, ShellTheme.horizontalPadding + bannerTrailingInset)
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
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 14)

            if showsDivider {
                Rectangle()
                    .fill(bannerBorder)
                    .frame(height: 0.5)
                    .padding(.leading, ShellTheme.horizontalPadding + 26)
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
                    .foregroundStyle(Color("StatusWarningIcon"))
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
        appearance == .shellLight ? ShellTheme.tertiaryText : Color.paper.opacity(0.6)
    }

    private var cardBackground: Color {
        appearance == .shellLight ? ShellTheme.sheetSecondaryBackground : Color.elevatedInk
    }

    private var cardBorder: Color {
        appearance == .shellLight ? ShellTheme.cardBorder : Color.paper.opacity(0.08)
    }

    private func acknowledgeAndPresent(_ alert: ServiceAlert) {
        ServiceAlertPushAckStore.acknowledge(alert)
        selectedAlert = alert
    }
}
