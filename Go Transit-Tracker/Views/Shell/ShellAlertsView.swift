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

struct StationServiceAlertScope {
    let stopCode: String
    let stationName: String
    let servedLines: [String]
    var initialAlerts: [ServiceAlert] = []

    func filter(_ alerts: [ServiceAlert]) -> [ServiceAlert] {
        StationDetailViewModel.filterAlerts(alerts, stopCode: stopCode, stationName: stationName, servedLines: servedLines)
    }

    func includes(lineCode: String) -> Bool {
        servedLines.contains { GOLine.normalizedCode($0) == GOLine.normalizedCode(lineCode) }
    }
}

struct ShellAlertsView: View {
    var stationScope: StationServiceAlertScope? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var viewModel: AlertsViewModel
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @ObservedObject private var closuresStore = PlannedClosuresStore.shared
    @Environment(\.openURL) private var openURL
    @State private var selectedAlert: ServiceAlert?
    @State private var showsAllClosures = false
    private static let collapsedClosureCount = 3

    private var lastOpenedAt: Date? { SharedDefaults.lastAlertsOpenedAt }

    var body: some View {
        content
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                VStack(spacing: 0) {
                    ShellSubpageHeader(title: "Service alerts")
                    if let stationScope {
                        Text(stationScope.stationName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, ShellTheme.horizontalPadding)
                            .padding(.bottom, 12)
                    }
                }
            }
        .fontDesign(.rounded)
        .task {
            if usesStationFixture { return }
            async let closures: Void = closuresStore.load()
            await AlertsFeed.ensureLoaded()
            markVisibleInboxOpened()
            await closures
        }
        .refreshable {
            if usesStationFixture { return }
            async let closures: Void = closuresStore.load(forceRefresh: true)
            await AlertsFeed.ensureLoaded(forceRefresh: true)
            markVisibleInboxOpened()
            await closures
        }
        .onChange(of: viewModel.sortedAlerts) { _, _ in markVisibleInboxOpened() }
        .onDisappear { markVisibleInboxOpened() }
        .shellSheet(item: $selectedAlert) { alert in
            ShellAlertDetailSheet(alert: alert)
                .environment(\.shellPaneClose, { selectedAlert = nil })
                .fontDesign(.rounded)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
        }
        .accessibilityIdentifier(stationScope == nil ? "alerts.inbox" : "station.scopedServiceAlerts")
    }

    private func markVisibleInboxOpened() {
        // Opening one station must not mark unrelated network notices as read.
        if stationScope == nil { viewModel.markAlertsOpened() }
    }

    private var usesStationFixture: Bool {
        #if DEBUG
        return stationScope != nil && ProcessInfo.processInfo.arguments.contains("-UITesting") && ProcessInfo.processInfo.arguments.contains("-UITestStationDetails")
        #else
        return false
        #endif
    }

    private var visibleAlerts: [ServiceAlert] {
        guard let stationScope else { return viewModel.filteredAlerts(for: .all) }
        let source = usesStationFixture || viewModel.sortedAlerts.isEmpty ? stationScope.initialAlerts : viewModel.sortedAlerts
        return stationScope.filter(source)
    }

    private var visibleSections: [AlertsSection] {
        stationScope == nil ? viewModel.groupedSections(for: .all) : StationDetailViewModel.groupedAlertSections(from: visibleAlerts)
    }

    private var visibleClosures: [PlannedClosure] {
        if usesStationFixture { return [] }
        guard let stationScope else { return closuresStore.closures }
        return closuresStore.closures.filter { stationScope.includes(lineCode: $0.lineCode) }
    }

    @ViewBuilder
    private var content: some View {
        let closures = visibleClosures
        if viewModel.isLoading && visibleAlerts.isEmpty && closures.isEmpty {
            alertSkeletonRows
        } else if let error = viewModel.error, visibleAlerts.isEmpty, closures.isEmpty {
            errorState(error)
        } else if visibleAlerts.isEmpty && closures.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !closures.isEmpty {
                        let visible = showsAllClosures ? closures : Array(closures.prefix(Self.collapsedClosureCount))
                        Section {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { index, closure in
                                Button {
                                    if let url = closure.noticeLink { openURL(url) }
                                } label: {
                                    closureRow(closure, showsDivider: index < visible.count - 1)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens GO's construction notice")
                            }
                            if closures.count > Self.collapsedClosureCount {
                                Button {
                                    withAnimation(.snappy) { showsAllClosures.toggle() }
                                } label: {
                                    Text(showsAllClosures ? "Show fewer" : "Show all \(closures.count) planned closures")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(ShellTheme.accent)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, ShellTheme.horizontalPadding + 28)
                                        .padding(.bottom, 12)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            sectionHeader("Planned closures")
                        }
                        if visibleAlerts.isEmpty {
                            sectionHeader("Service alerts")
                            Text("No active service alerts right now")
                                .font(.system(size: 14))
                                .foregroundStyle(ShellTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, ShellTheme.horizontalPadding)
                                .padding(.vertical, 12)
                        }
                    }
                    ForEach(visibleSections) { section in
                        Section {
                            ForEach(Array(section.alerts.enumerated()), id: \.element.id) { index, alert in
                                Button {
                                    if stationScope != nil || !navigation.pushOntoPane(.serviceAlert(alert)) { selectedAlert = alert }
                                } label: {
                                    if stationScope != nil {
                                        ServiceAlertRow(alert: alert, showsDivider: index < section.alerts.count - 1, showsUnreadIndicator: false)
                                    } else {
                                        alertRow(alert, isUnread: viewModel.isUnread(alert, since: lastOpenedAt), showsDivider: index < section.alerts.count - 1)
                                    }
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

    /// Notice-derived closure: GO hasn't published the schedule yet, so it's labelled as such.
    private func closureRow(_ closure: PlannedClosure, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color("StatusWarning"))
                    .frame(width: 16)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(closure.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    chipRow([closure.lineName])

                    Text(closure.whenLabel)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ShellTheme.secondaryText)

                    if !closure.summary.isEmpty {
                        Text(closure.summary)
                            .font(.system(size: 14))
                            .foregroundStyle(ShellTheme.secondaryText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 4) {
                        Text("From GO's construction notice · Not in the schedule yet, details may change")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .padding(.top, 2)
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
        .accessibilityElement(children: .combine)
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
            Text(LocalizedStringKey(title)).textCase(.uppercase)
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
                    .foregroundStyle(Color("StatusWarningIcon"))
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
            Text(String(localized: String.LocalizationValue(title)).uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
