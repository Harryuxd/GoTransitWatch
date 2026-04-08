import SwiftUI

// MARK: - Alerts View
struct AlertsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let showsNavigationContainer: Bool
    @StateObject private var viewModel = AlertsViewModel()
    @State private var selectedFilter: AlertFilter = .all

    init(showsNavigationContainer: Bool = true) {
        self.showsNavigationContainer = showsNavigationContainer
    }

    enum AlertFilter: String, CaseIterable {
        case all         = "All"
        case service     = "Service"
        case information = "Info"
    }

    var filteredAlerts: [ServiceAlert] {
        switch selectedFilter {
        case .all:         return viewModel.allAlerts
        case .service:     return viewModel.serviceAlerts
        case .information: return viewModel.infoAlerts
        }
    }

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    @ViewBuilder
    private var alertsContent: some View {
        Group {
            if isPadLayout {
                ScrollView {
                    HStack {
                        Spacer(minLength: 0)
                        VStack(spacing: 0) {
                            filterBar
                            alertsBody
                        }
                        .frame(maxWidth: 840)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                }
            } else {
                VStack(spacing: 0) {
                    filterBar
                    alertsBody
                }
            }
        }
    }

    private var filterBar: some View {
        Picker("Filter", selection: $selectedFilter) {
            ForEach(AlertFilter.allCases, id: \.self) { f in
                Text(f.rawValue).tag(f)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(UIColor.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder
    private var alertsBody: some View {
        if viewModel.isLoading {
            VStack {
                Spacer()
                ProgressView().tint(Color("GOGreen"))
                Spacer()
            }
        } else if filteredAlerts.isEmpty {
            NoAlertsView()
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filteredAlerts) { alert in
                        AlertCard(alert: alert)
                    }
                }
                .padding(16)
            }
            .background(Color(UIColor.systemGroupedBackground))
        }
    }

    var body: some View {
        Group {
            if showsNavigationContainer {
                NavigationStack {
                    alertsContent
                        .navigationTitle("Service Alerts")
                        .navigationBarTitleDisplayMode(.large)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                if !viewModel.allAlerts.isEmpty {
                                    Text("\(viewModel.allAlerts.count)")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.red)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                }
            } else {
                alertsContent
                    .navigationTitle("Service Alerts")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task { await viewModel.loadAlerts() }
    }
}

// MARK: - Alert Card
struct AlertCard: View {
    let alert: ServiceAlert
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(alert.severity.color.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: alert.severity.iconName)
                        .font(.system(size: 18))
                        .foregroundColor(alert.severity.color)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(alert.alertTitle ?? "Service Alert")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let lines = alert.affectedLines {
                        HStack(spacing: 5) {
                            Image(systemName: "train.side.front.car")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            Text(lines)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        expanded.toggle()
                    }
                } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(UIColor.systemGray6))
                        .clipShape(Circle())
                }
            }
            .padding(16)

            // Expanded details
            if expanded {
                Divider()
                    .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 10) {
                    if let desc = alert.alertDescription {
                        Text(desc)
                            .font(.body)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 16) {
                        if let start = alert.startDate {
                            Label(start, systemImage: "calendar")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let end = alert.endDate, end != alert.startDate {
                            Label(end, systemImage: "calendar.badge.clock")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(Color(UIColor.systemBackground))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(alert.severity.color.opacity(0.2), lineWidth: 1.5)
        )
        // Left accent stripe
        .overlay(
            HStack {
                Rectangle()
                    .fill(alert.severity.color)
                    .frame(width: 4)
                    .cornerRadius(4)
                Spacer()
            }
        )
        .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

// MARK: - No Alerts View
struct NoAlertsView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 60))
                .foregroundColor(Color("GOGreen"))
            Text("All Clear")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(.primary)
            Text("No active service alerts at this time")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
    }
}
