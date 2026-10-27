//
//  ShellAlertsView.swift
//  Go Transit-Tracker
//
//  White, alerts inbox for the V2 shell. Mirrors the classic
//  `AlertsView` data (same `AlertsViewModel`) but renders on the light sheet
//  surface with a fixed `ShellSheetHeader` so it matches My Trips / Union /
//  Settings. The dark `AlertsView` is untouched (still used by the
//  classic shell + iPad).
//

import SwiftUI

struct ShellAlertsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: AlertsViewModel
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @State private var selectedAlert: ServiceAlert?

    private var lastOpenedAt: Date? { SharedDefaults.lastAlertsOpenedAt }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                ShellSubpageHeader(title: "Service alerts")
            }
        .fontDesign(.rounded)
        .task {
            await AlertsFeed.ensureLoaded()
            viewModel.markAlertsOpened()
        }
        .refreshable {
            await AlertsFeed.ensureLoaded(forceRefresh: true)
            viewModel.markAlertsOpened()
        }
        .onAppear { viewModel.markAlertsOpened() }
        .onChange(of: viewModel.sortedAlerts) { _, _ in viewModel.markAlertsOpened() }
        .onDisappear { viewModel.markAlertsOpened() }
        .shellSheet(item: $selectedAlert) { alert in
            ShellAlertDetailSheet(alert: alert)
                .fontDesign(.rounded)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.allAlerts.isEmpty {
            alertSkeletonRows
        } else if let error = viewModel.error, viewModel.allAlerts.isEmpty {
            errorState(error)
        } else if viewModel.filteredAlerts(for: .all).isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.groupedSections(for: .all)) { section in
                        Section {
                            ForEach(Array(section.alerts.enumerated()), id: \.element.id) { index, alert in
                                Button {
                                    if !navigation.pushOntoPane(.serviceAlert(alert)) { selectedAlert = alert }
                                } label: {
                                    alertRow(
                                        alert,
                                        isUnread: viewModel.isUnread(alert, since: lastOpenedAt),
                                        showsDivider: index < section.alerts.count - 1
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            sectionHeader(section.title)
                        }
                    }
                }
                .padding(.bottom, ShellTheme.chromeInset)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var alertSkeletonRows: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(ShellTheme.fieldBackground)
                            .frame(width: 8, height: 8)
                            .padding(.top, 6)
                        VStack(alignment: .leading, spacing: 8) {
                            ShellSkeleton.block(width: 190, height: 16)
                            ShellSkeleton.capsule(width: 116, height: 20)
                            ShellSkeleton.block(width: 248, height: 13, cornerRadius: 4)
                            ShellSkeleton.block(width: 80, height: 11, cornerRadius: 4)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.vertical, 16)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Loading service alerts")
                    .shimmering()

                    if index < 3 {
                        Rectangle()
                            .fill(ShellTheme.cardBorder)
                            .frame(height: 0.5)
                            .padding(.leading, ShellTheme.horizontalPadding + 20)
                    }
                }
            }
            .padding(.bottom, ShellTheme.chromeInset)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Rows

    private func alertRow(_ alert: ServiceAlert, isUnread: Bool, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(isUnread ? ShellTheme.late : Color.clear)
                    .frame(width: 8, height: 8)
                    .padding(.top, 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text(alert.alertTitle ?? "Service alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if !alert.affectedChipLabels.isEmpty {
                        chipRow(alert.affectedChipLabels)
                    }

                    if !alert.previewBody.isEmpty {
                        Text(alert.previewBody)
                            .font(.system(size: 14))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !alert.relativeTimestamp.isEmpty {
                        Text(alert.relativeTimestamp)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShellTheme.tertiaryText)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)

            if showsDivider {
                Rectangle()
                    .fill(ShellTheme.cardBorder)
                    .frame(height: 0.5)
                    .padding(.leading, ShellTheme.horizontalPadding + 20)
            }
        }
        .background(ShellTheme.sheetBackground)
        .contentShape(Rectangle())
    }

    private func chipRow(_ labels: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(labels, id: \.self) { label in
                    AlertChipPill(label: label, isDarkBackground: false)
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .semibold))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.tertiaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    // MARK: - States

    private func centered<V: View>(@ViewBuilder _ inner: () -> V) -> some View {
        VStack { Spacer(); inner(); Spacer() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(ShellTheme.onTime)
                Text("All clear")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text("No active service alerts at this time")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)
        }
    }

    private func errorState(_ message: String) -> some View {
        centered {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color("StatusWarning"))
                Text("Alerts unavailable")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await AlertsFeed.ensureLoaded(forceRefresh: true) }
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ShellTheme.onAccent)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(ShellTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 40)
        }
    }
}

// MARK: - Light detail sheet

struct ShellAlertDetailSheet: View {
    let alert: ServiceAlert

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(alert.alertTitle ?? "Service alert")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if !alert.affectedChipLabels.isEmpty {
                    chipRow(alert.affectedChipLabels)
                }

                if let detail = alert.alertDescription, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !alert.previewBody.isEmpty {
                    Text(alert.previewBody)
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                metadataSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(ShellTheme.sheetBackground)
        .shellPinnedHeader {
            ShellSheetHeader(title: "Alert")
        }
        .onAppear { ServiceAlertPushAckStore.acknowledge(alert) }
    }

    private func chipRow(_ labels: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(labels, id: \.self) { label in
                    AlertChipPill(label: label, isDarkBackground: true)
                }
            }
        }
    }

    @ViewBuilder
    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let lines = alert.affectedLines, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AFFECTED LINES")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ShellTheme.tertiaryText)
                    chipRow(lines.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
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
        .padding(.top, 4)
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SOURCE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            if let url = URL(string: "https://www.gotransit.com/en/service-updates/service-updates") {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("Metrolinx Service Updates")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(ShellTheme.accent)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.accent)
                    }
                }
            } else {
                Text("Metrolinx")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ShellTheme.primaryText)
            }
        }
    }

    private func metadataRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
