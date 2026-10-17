//
//  MyTrainsV2View.swift
//  Go Transit-Tracker
//
//  V2 “My Trips” — only trips the rider added (saved list / Live Activity
//  tracking). Plan-a-trip and discover live on the Home tab.
//

import SwiftUI
import Combine

struct MyTrainsV2View: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var tracker = TrainTrackingManager.shared

    @State private var now = Date()
    @State private var showingHistory = false

    private var rows: [TripReminderPayload] {
        let visible = tracker.savedTrips.filter { !tracker.savedTripShouldPrune($0, now: now) }
        return visible.sorted { lhs, rhs in
            let lhsLive = tracker.hasLiveActivity(forTripID: lhs.id)
            let rhsLive = tracker.hasLiveActivity(forTripID: rhs.id)
            if lhsLive != rhsLive { return lhsLive }
            return lhs.departureDate < rhs.departureDate
        }
    }

    var body: some View {
        Group {
            if rows.isEmpty {
                GeometryReader { geometry in
                    ScrollView {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            emptyState
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: geometry.size.height)
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.bottom, ShellTheme.chromeInset)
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
        .background(ShellTheme.sheetBackground)
        .shellPinnedHeader {
            ShellSheetHeader(title: "My Trips") {
                Button {
                    ShellHaptics.selection()
                    showingHistory = true
                } label: {
                    ShellHeaderCircleButton(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trip History")
            }
        }
        .shellSheet(isPresented: $showingHistory) {
            MyTrainsHistoryView()
                .environmentObject(navigation)
                .environmentObject(settings)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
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
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now = $0 }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
            Task { await tracker.refreshMyTrainsWhileVisible(now: value) }
        }
    }

    private func deleteRows(_ offsets: IndexSet) {
        let ids = offsets.map { rows[$0].id }
        ShellHaptics.trainRemoved()
        for id in ids {
            Task { await tracker.untrack(tripID: id) }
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
                Text("No Saved Trips")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                Text("Add any train or bus trip from Search to see it here.")
                    .font(.system(size: 14))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }

            Button {
                ShellHaptics.selection()
                navigation.isPresentingUPExpressTab = false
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

    private func openDetail(for payload: TripReminderPayload) {
        guard let selection = ShellTripFactory.selection(from: payload, now: now) else { return }
        ShellHaptics.lightImpact()
        navigation.presentTripDetail(selection)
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
