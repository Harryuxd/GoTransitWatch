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
        List {
            Section {
                ForEach(LiveActivityDebugPhase.allCases) { phase in
                    Button {
                        Task { await present(phase) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(phase.title)
                                    .foregroundStyle(Color.paper)
                                Spacer()
                                if lastPresented == phase, tracker.isPresentingDebugPhasePreview {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.lime)
                                }
                            }
                            Text(phase.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isWorking)
                }
            } header: {
                Text("Force phase")
            } footer: {
                Text("Requires Live Activities enabled (Settings → Face ID & Passcode / Screen Time may also restrict them). After tapping, lock the phone — the mock stays until you end it or pick another phase.")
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
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("LA phases")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color.ink)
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
