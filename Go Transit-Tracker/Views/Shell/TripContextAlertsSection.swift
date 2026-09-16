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

struct TripContextAlertsSection: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let refreshTrigger: UUID
    var appearance: TripContextAlertsAppearance = .shellLight

    @StateObject private var alertsViewModel = AlertsViewModel()
    @State private var selectedAlert: ServiceAlert?
    @State private var didLoadOnce = false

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
            if !didLoadOnce || (alertsViewModel.isLoading && alertsViewModel.allAlerts.isEmpty) {
                loadingBlock
            } else if !relevantAlerts.isEmpty {
                content
            }
        }
        .task(id: refreshTrigger) {
            await alertsViewModel.loadAlerts(forceRefresh: didLoadOnce)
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
