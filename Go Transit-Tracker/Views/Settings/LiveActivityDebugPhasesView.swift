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
                Section {
                    Button {
                        Task {
                            isWorking = true
                            await TrackedTripNotificationManager.shared.sendTestArrivalNotification()
                            statusMessage = "Dispatched 'Welcome to Union Station!' tap-off banner with live weather. Check your notifications!"
                            isWorking = false
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge.fill")
                                .font(.title3)
                                .foregroundStyle(ShellTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Test Arrival & Tap-Off Banner")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(ShellTheme.primaryText)
                                Text("Welcome to Union Station! · Tap-off reminder")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(isWorking)
                    .listRowBackground(ShellTheme.cardBackground)
                } header: {
                    Text("Arrival Notification Preview")
                } footer: {
                    Text("Immediately dispatches the Flighty-style arrival notification with live station weather and PRESTO tap-off reminder directly to your lock screen.")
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
                        Text(category.rawValue)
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
