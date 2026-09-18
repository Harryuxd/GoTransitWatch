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
    @ObservedObject private var tracker = TrainTrackingManager.shared

    @State private var now = Date()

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
                }
            }
        }
        .background(ShellTheme.sheetBackground)
        .shellPinnedHeader {
            ShellSheetHeader(title: "My Trains")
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
        for id in ids {
            Task { await tracker.untrack(tripID: id) }
        }
    }

    private var emptyState: some View {
        Button {
            navigation.isPresentingSearchTab = true
        } label: {
            VStack(spacing: 10) {
                Text("Let's ride somewhere")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)

                HStack(spacing: 4) {
                    Text("Tap")
                    ZStack {
                        Circle()
                            .fill(ShellTheme.cardBorder)
                        Image(systemName: "signpost.right.and.left.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    .frame(width: 24, height: 24)
                    Text("Routes")
                        .fontWeight(.semibold)
                    Text("to add your next train")
                }
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.tertiaryText)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Let's ride somewhere. Tap Routes to add your next train.")
    }

    private func openDetail(for payload: TripReminderPayload) {
        guard let selection = ShellTripFactory.selection(from: payload, now: now) else { return }
        navigation.presentTripDetail(selection)
    }
}
