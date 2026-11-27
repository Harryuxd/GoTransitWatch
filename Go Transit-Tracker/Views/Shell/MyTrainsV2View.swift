//
//  MyTrainsV2View.swift
//  Go Transit-Tracker
//
//  V2 “My Trips” — only trips the rider added (saved list / Live Activity
//  tracking). Plan-a-trip and discover live on the Home tab.
//

import SwiftUI
import Combine

enum MyTripsScope: CaseIterable {
    case current
    case past

    var title: String {
        switch self {
        case .current: return String(localized: "Current")
        case .past: return String(localized: "Past")
        }
    }
}

struct MyTrainsV2View: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    /// Set in the iPhone Duo panel, where Settings lives in the vertical bar instead.
    @Environment(\.shellTabPanelWidth) private var panelWidth
    /// Side panel (iPad, open iPhone Duo) only: hides the panel, from a button beside the header controls.
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    /// The map shows its own Settings button while the sheet is below full height.
    @Environment(\.shellSettingsOnMap) private var settingsOnMap
    /// Full-height sheet on iPhone Duo's closed display: the header is level with the
    /// status column, so its controls float bottom-trailing instead (as Routes' filter does).
    @State private var headerBesideStatusColumn = false

    private var floatsSettings: Bool { panelWidth == nil && headerBesideStatusColumn }
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var historyStore = TransitHistoryStore.shared

    @State private var now = Date()
    @State private var scope: MyTripsScope = .current

    /// Active and upcoming trips, newest added first (a live-tracked trip stays on top).
    /// A trip moves to Past once its train reaches the rider's stop.
    private var rows: [TripReminderPayload] {
        let visible = tracker.savedTrips.filter { !tracker.savedTripShouldPrune($0, now: now) }
        return visible.sorted { lhs, rhs in
            let lhsLive = tracker.hasLiveActivity(forTripID: lhs.id)
            let rhsLive = tracker.hasLiveActivity(forTripID: rhs.id)
            if lhsLive != rhsLive { return lhsLive }
            let lhsAdded = tracker.trackedDate(for: lhs.id) ?? .distantPast
            let rhsAdded = tracker.trackedDate(for: rhs.id) ?? .distantPast
            if lhsAdded != rhsAdded { return lhsAdded > rhsAdded }
            return lhs.departureDate < rhs.departureDate
        }
    }

    /// Completed rides and removed trips held for at least one stop, newest first.
    private var pastTrips: [CompletedTrackedTrip] {
        let currentIDs = Set(rows.map(\.id))
        var seen = Set<String>()
        return historyStore.completedTrips
            .filter { !currentIDs.contains($0.id) && seen.insert($0.id).inserted }
            .sorted { $0.departureDate > $1.departureDate }
    }

    private var currentYear: Int {
        Calendar.current.component(.year, from: now)
    }

    private var hasWrappedRides: Bool {
        !historyStore.trips(in: currentYear).isEmpty
    }

    var body: some View {
        Group {
            switch scope {
            case .current: currentContent
            case .past: pastContent
            }
        }
        .background(ShellTheme.sheetBackground)
        .shellPinnedHeader { pinnedHeader }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if floatsSettings {
                ShellHiddenWhileSettingsOpen { ShellFloatingHeaderControls { settingsButton } }
            }
        }
        .onAppear {
            now = Date()
            Task {
                await tracker.refreshMyTrainsWhileVisible(now: now)
            }
        }
        .onScheduleResume { _, current in
            now = current
            Task { await tracker.refreshFromUserPull(now: current) }
        }
        // Row countdowns tick on their own; the list clock only moves trips
        // between states, so a 15 s cadence avoids rebuilding every row each second.
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { now = $0 }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
            Task { await tracker.refreshMyTrainsWhileVisible(now: value) }
        }
    }

    // MARK: - Header

    private var pinnedHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text("My Trips")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if panelWidth == nil && !floatsSettings && !settingsOnMap {
                    ShellHiddenWhileSettingsOpen { settingsButton }
                }
                if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
            }
            .shellReportsBesideStatusColumn($headerBesideStatusColumn)

            scopeToggle
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .shellTabHeaderTopPadding()
        .padding(.bottom, ShellTheme.sheetHeaderBottomPadding)
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var settingsButton: some View {
        Button {
            ShellHaptics.selection()
            navigation.isPresentingSettings = true
        } label: {
            Image(systemName: "gear")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Settings")
    }

    private var scopeToggle: some View {
        HStack(spacing: 2) {
            scopeSegment(.current)
            scopeSegment(.past)
        }
        .animation(.easeInOut(duration: 0.2), value: scope)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Trip scope")
    }

    @ViewBuilder
    private func scopeSegment(_ segment: MyTripsScope) -> some View {
        let isActive = scope == segment
        Button {
            ShellHaptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) { scope = segment }
        } label: {
            Group {
                if isActive {
                    Text(segment.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .shellGlassCapsule()
                } else {
                    Text(segment.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - Current

    @ViewBuilder
    private var currentContent: some View {
        if rows.isEmpty {
            centeredEmptyState(emptyState)
        } else {
            List {
                if let error = tracker.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(ShellTheme.secondaryText)
                        .shellScheduleListRowChrome()
                }
                ForEach(rows, id: \.id) { payload in
                    let isActive = tracker.hasLiveActivity(forTripID: payload.id)
                    ShellTripReminderRow(
                        payload: payload,
                        now: now,
                        isActive: isActive,
                        onTap: { openDetail(for: payload) }
                    )
                    .shellScheduleListRowChrome()
                }
                .onDelete(perform: deleteRows)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .refreshable {
                now = Date()
                await tracker.refreshFromUserPull(now: now)
                ShellHaptics.refreshCompleted()
            }
        }
    }

    // MARK: - Past

    @ViewBuilder
    private var pastContent: some View {
        if pastTrips.isEmpty {
            centeredEmptyState(pastEmptyState)
        } else {
            List {
                if hasWrappedRides {
                    wrappedBanner
                        .shellScheduleListRowChrome()
                }
                ForEach(pastTrips, id: \.id) { trip in
                    ShellTripReminderRow(
                        payload: ShellTripFactory.payload(from: trip),
                        now: now,
                        isActive: false,
                        startsExpanded: false,
                        showsTripDate: true,
                        onTap: { openDetail(for: trip) }
                    )
                    .shellScheduleListRowChrome()
                }
                .onDelete(perform: deletePastRows)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
        }
    }

    private var wrappedBanner: some View {
        Button {
            ShellHaptics.selection()
            navigation.presentWrapped(year: currentYear)
        } label: {
            HStack(spacing: 12) {
                Image("TransitWrappedIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(String(currentYear)) Transit Wrapped")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text("Take a look")
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func centeredEmptyState<Content: View>(_ content: Content) -> some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    content
                    Spacer(minLength: 0)
                }
                .frame(minHeight: geometry.size.height)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.bottom, ShellTheme.chromeInset)
    }

    private func deleteRows(_ offsets: IndexSet) {
        let ids = offsets.map { rows[$0].id }
        ShellHaptics.trainRemoved()
        for id in ids {
            AppAnalytics.logEvent(.tripRemoved(source: "my_trips_swipe"))
            Task { await tracker.untrack(tripID: id) }
        }
    }

    private func deletePastRows(_ offsets: IndexSet) {
        let ids = offsets.map { pastTrips[$0].id }
        ShellHaptics.trainRemoved()
        for id in ids {
            historyStore.deleteTrip(id: id)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.elevatedInk)
                    .frame(width: 56, height: 56)
                Image(systemName: "tram.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }

            VStack(spacing: 6) {
                Text("No Trips Added")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                Text("Add any train or bus trip to track it here.")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }

            Button {
                ShellHaptics.selection()
                navigation.isPresentingBusesTab = false
                navigation.isPresentingSearchTab = true
            } label: {
                findTrainButtonLabel
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityHint("Opens Search to choose a train or bus trip.")
        }
        .padding(.horizontal, 32)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var findTrainButtonLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .bold))
            Text("Find a trip")
                .font(.system(size: 17, weight: .semibold))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .modifier(MyTrainsFindTrainCapsuleStyle())
    }

    private var pastEmptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.elevatedInk)
                    .frame(width: 56, height: 56)
                Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }

            VStack(spacing: 6) {
                Text("No Past Trips")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                Text("Trips you add to My Trips show here after they finish.")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func openDetail(for payload: TripReminderPayload) {
        guard let selection = ShellTripFactory.selection(from: payload, now: now) else { return }
        ShellHaptics.lightImpact()
        navigation.presentTripDetail(selection, source: .myTrips)
    }

    private func openDetail(for trip: CompletedTrackedTrip) {
        guard let selection = ShellTripFactory.selection(from: trip, now: now) else { return }
        ShellHaptics.lightImpact()
        navigation.presentTripDetail(selection, source: .myTripsPast)
    }
}

// MARK: - Find a trip CTA

private struct MyTrainsFindTrainCapsuleStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .foregroundStyle(Color.lime)
                .shellGlassCapsule()
        } else {
            content
                .foregroundStyle(Color.contrastTextOnLime)
                .background(Color.lime, in: Capsule())
        }
        #else
        content
            .foregroundStyle(Color.contrastTextOnLime)
            .background(Color.lime, in: Capsule())
        #endif
    }
}
