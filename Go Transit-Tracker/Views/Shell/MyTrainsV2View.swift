//
//  MyTrainsV2View.swift
//  Go Transit-Tracker
//
//  V2 “My Trains” — only trips the rider added (saved list / Live Activity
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
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    emptyState
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, ShellTheme.horizontalPadding)
                .padding(.bottom, ShellTheme.chromeInset)
            } else {
                List {
                    ForEach(rows, id: \.id) { payload in
                        let isActive = tracker.hasLiveActivity(forTripID: payload.id)
                        ShellTripReminderRow(
                            payload: payload,
                            now: now,
                            isActive: isActive,
                            motionLabel: isActive ? tracker.motionLabel : nil,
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
            ShellSheetHeader(title: "My Trains") {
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
        .sheet(isPresented: $showingHistory) {
            MyTrainsHistoryView()
                .environmentObject(navigation)
                .environmentObject(settings)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .appPreferredColorScheme()
        }
        .onAppear {
            Task {
                now = Date()
                await tracker.refreshMyTrainsWhileVisible(now: now)
            }
        }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { value in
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
            VStack(spacing: 12) {
                Text("Keep your next train handy")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)

                Text("In Routes, choose your stations, then swipe left on a train and tap Add.")
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)

                Text("Find it here to check departure times and trip details without searching again.")
                    .font(.system(size: 15))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .multilineTextAlignment(.center)

                Button {
                    ShellHaptics.selection()
                    navigation.isPresentingUPExpressTab = false
                    navigation.isPresentingSearchTab = true
                } label: {
                    Label("Find a train", systemImage: "signpost.right.and.left.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ShellTheme.accent)
                .accessibilityHint("Opens Routes to choose stations and add a train.")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func openDetail(for payload: TripReminderPayload) {
        guard let selection = ShellTripFactory.selection(from: payload, now: now) else { return }
        ShellHaptics.lightImpact()
        navigation.presentTripDetail(selection)
    }
}
