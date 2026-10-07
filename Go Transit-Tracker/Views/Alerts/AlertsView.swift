import SwiftUI

//
//  AlertsView.swift
//  Citizen-style flat service alerts inbox on the ink canvas.
//

struct AlertsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let showsNavigationContainer: Bool
    @EnvironmentObject private var viewModel: AlertsViewModel
    @State private var selectedAlert: ServiceAlert?

    init(showsNavigationContainer: Bool = true) {
        self.showsNavigationContainer = showsNavigationContainer
    }

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    private var lastOpenedAt: Date? {
        SharedDefaults.lastAlertsOpenedAt
    }

    @ViewBuilder
    private var alertsContent: some View {
        Group {
            if isPadLayout {
                ScrollView {
                    HStack {
                        Spacer(minLength: 0)
                        alertsBody
                            .frame(maxWidth: 840)
                        Spacer(minLength: 0)
                    }
                }
            } else {
                alertsBody
            }
        }
        .background(Color.ink)
    }

    @ViewBuilder
    private var alertsBody: some View {
        if viewModel.isLoading && viewModel.allAlerts.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { index in
                        HStack(alignment: .top, spacing: 12) {
                            Circle()
                                .fill(Color.elevatedInk)
                                .frame(width: 8, height: 8)
                                .padding(.top, 6)
                            VStack(alignment: .leading, spacing: 8) {
                                ShellSkeleton.block(width: 190, height: 16, fill: Color.elevatedInk)
                                ShellSkeleton.capsule(width: 112, height: 20, fill: Color.elevatedInk)
                                ShellSkeleton.block(width: 250, height: 13, cornerRadius: 4, fill: Color.elevatedInk)
                                ShellSkeleton.block(width: 76, height: 11, cornerRadius: 4, fill: Color.elevatedInk)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, FlightyTheme.horizontalPadding)
                        .padding(.vertical, 16)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Loading service alerts")
                        .shimmering()

                        if index < 3 {
                            Rectangle()
                                .fill(Color.paper.opacity(0.08))
                                .frame(height: 0.5)
                                .padding(.leading, FlightyTheme.horizontalPadding + 20)
                        }
                    }
                }
            }
            .background(Color.ink)
        } else if let error = viewModel.error, viewModel.allAlerts.isEmpty {
            AlertsErrorView(message: error) {
                Task { await AlertsFeed.ensureLoaded(forceRefresh: true) }
            }
        } else if viewModel.filteredAlerts(for: .all).isEmpty {
            NoAlertsView()
        } else {
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(viewModel.groupedSections(for: .all)) { section in
                        Section {
                            ForEach(Array(section.alerts.enumerated()), id: \.element.id) { index, alert in
                                Button {
                                    selectedAlert = alert
                                } label: {
                                    ServiceAlertRow(
                                        alert: alert,
                                        isUnread: viewModel.isUnread(alert, since: lastOpenedAt),
                                        style: .full,
                                        showsDivider: index < section.alerts.count - 1
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            AlertsSectionHeader(title: section.title)
                        }
                    }
                }
            }
            .background(Color.ink)
        }
    }

    var body: some View {
        Group {
            if showsNavigationContainer {
                NavigationStack {
                    alertsContent
                        .navigationTitle("Alerts")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbarBackground(Color.ink, for: .navigationBar)
                }
            } else {
                alertsContent
                    .navigationTitle("Alerts")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(Color.ink, for: .navigationBar)
            }
        }
        .task { await AlertsFeed.ensureLoaded() }
        .refreshable { await AlertsFeed.ensureLoaded(forceRefresh: true) }
        .onAppear { viewModel.markAlertsOpened() }
        .shellSheet(item: $selectedAlert) { alert in
            ServiceAlertDetailSheet(alert: alert)
        }
    }
}

// MARK: - Alerts Error View
struct AlertsErrorView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundColor(.orange)
            Text("Alerts unavailable")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(.paper)
            Text(message)
                .font(.body)
                .foregroundColor(.paper.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button(action: onRetry) {
                Label("Retry", systemImage: "arrow.clockwise")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(Color.ink)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.lime)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink)
    }
}

// MARK: - No Alerts View
struct NoAlertsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 60))
                .foregroundColor(Color.lime)
            Text("All clear")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.paper)
            Text("No active service alerts at this time")
                .font(.body)
                .foregroundColor(.paper.opacity(0.55))
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ink)
    }
}
