//
//  LiveActivityDebugPhasesView.swift
//  Go Transit-Tracker
//
//  DEBUG Settings screen: tap a phase to start a synthetic tracking Live Activity
//  on device. Lock the phone to inspect the Lock Screen card + bottom status strip.
//  Does not poll Metrolinx and does not star the trip on Tracked.
//

#if DEBUG
import SwiftUI
import ActivityKit

struct LiveActivityDebugPhasesView: View {
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @State private var lastPresented: LiveActivityDebugPhase?
    @State private var statusMessage: String?
    @State private var isWorking = false

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Live Activity phases")

            List {
                ForEach(TrackedTripDebugNotificationCategory.allCases) { category in
                    let samples = TrackedTripDebugNotification.allCases.filter { $0.category == category }
                    Section {
                        ForEach(samples) { sample in
                            Button {
                                Task { await sendNotification(sample) }
                            } label: {
                                notificationRow(title: sample.menuTitle, subtitle: sample.menuSubtitle)
                            }
                            .disabled(isWorking)
                            .listRowBackground(ShellTheme.cardBackground)
                        }
                    } header: {
                        Text("Notifications · \(category.rawValue)")
                    } footer: {
                        if category == TrackedTripDebugNotificationCategory.allCases.last {
                            Text("Fires immediately through the same delivery path as real tracking alerts (bypasses notification toggles for QA). If nothing appears, allow notifications when prompted or in Settings.")
                        }
                    }
                }

                ForEach(LiveActivityDebugCategory.allCases) { category in
                    let phases = LiveActivityDebugPhase.allCases.filter { $0.category == category }
                    Section {
                        ForEach(phases) { phase in
                            Button {
                                Task { await present(phase) }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(phase.title)
                                            .foregroundStyle(ShellTheme.primaryText)
                                        Spacer()
                                        if lastPresented == phase, tracker.isPresentingDebugPhasePreview {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(ShellTheme.accent)
                                        }
                                    }
                                    Text(phase.detail)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(isWorking)
                            .listRowBackground(ShellTheme.cardBackground)
                        }
                    } header: {
                        Text("Live Activity · \(category.rawValue)")
                    } footer: {
                        if category == LiveActivityDebugCategory.allCases.last {
                            Text("Requires Live Activities enabled. Tap any phase, then lock your phone to inspect the Lock Screen card + bottom status strip.")
                        }
                    }
                }

                if tracker.isPresentingDebugPhasePreview {
                    Section {
                        Button(role: .destructive) {
                            Task {
                                isWorking = true
                                await tracker.endDebugPhasePreview()
                                lastPresented = nil
                                statusMessage = "Ended debug Live Activity."
                                isWorking = false
                            }
                        } label: {
                            Label("End debug Live Activity", systemImage: "xmark.circle")
                        }
                        .disabled(isWorking)
                        .listRowBackground(ShellTheme.cardBackground)
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(ShellTheme.cardBackground)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func notificationRow(title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.badge.fill")
                .font(.title3)
                .foregroundStyle(ShellTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(ShellTheme.primaryText)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    private func sendNotification(_ sample: TrackedTripDebugNotification) async {
        isWorking = true
        defer { isWorking = false }
        if let error = await TrackedTripNotificationManager.shared.sendDebugTrackedTripNotification(sample) {
            statusMessage = error
        } else {
            statusMessage = "Sent “\(sample.menuTitle)”. Check Notification Center or the lock screen banner."
        }
    }

    private func present(_ phase: LiveActivityDebugPhase) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await tracker.presentDebugPhasePreview(phase)
            lastPresented = phase
            statusMessage = "Showing \(phase.title). Lock your phone to inspect."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
#endif
