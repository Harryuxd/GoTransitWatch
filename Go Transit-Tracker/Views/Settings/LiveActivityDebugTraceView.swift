//
//  LiveActivityDebugTraceView.swift
//  Go Transit-Tracker
//
//  DEBUG: recent Live Activity local refreshes and push registration events.
//

#if DEBUG
import SwiftUI
import UIKit

struct LiveActivityDebugTraceView: View {
    @ObservedObject private var store = LiveActivityDebugTraceStore.shared
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @State private var didCopyTrace = false

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Live Activity trace") {
                HStack(spacing: 8) {
                    Button(didCopyTrace ? "Copied" : "Copy") {
                        ShellHaptics.heavyImpact()
                        UIPasteboard.general.string = store.exportPlainText()
                        didCopyTrace = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            didCopyTrace = false
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .disabled(store.entries.isEmpty)

                    Button("Clear") {
                        ShellHaptics.heavyImpact()
                        store.clear()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.red)
                    .disabled(store.entries.isEmpty)
                }
            }

            List {
                Section("Push server") {
                    LabeledContent("Configured") {
                        Text(LiveActivityPushConfig.isConfigured ? "Yes" : "No")
                            .foregroundStyle(LiveActivityPushConfig.isConfigured ? ShellTheme.accent : .secondary)
                    }
                    if let host = LiveActivityPushConfig.baseURL?.host {
                        LabeledContent("Host", value: host)
                    }
                    LabeledContent("APNs env", value: apnsEnvironmentLabel)
                    if let issue = LiveActivityPushConfig.configurationIssue {
                        Text(issue)
                            .font(.footnote)
                            .foregroundStyle(Color("StatusWarning"))
                            .textSelection(.enabled)
                    }
                }
                .listRowBackground(ShellTheme.cardBackground)

                Section("Active session") {
                    if tracker.isTracking, let payload = tracker.activeTrackingPayload {
                        LabeledContent("Route", value: payload.routeLabel)
                        LabeledContent("Status", value: payload.statusLabel)
                        if let detail = payload.statusDetail, !detail.isEmpty {
                            LabeledContent("Detail", value: detail)
                        }
                        LabeledContent("Arrival") {
                            Text(payload.arrivalDate, style: .time)
                        }
                    } else {
                        Text("No tracking Live Activity")
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(ShellTheme.cardBackground)

                Section {
                    if store.entries.isEmpty {
                        Text("No events yet. Start tracking a trip (foreground) or register push, then return here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.entries) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.kind.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(kindColor(entry.kind))
                                    Spacer()
                                    Text(entry.date, style: .time)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(ShellTheme.primaryText)
                                if let detail = entry.detail, !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text("Event log (newest first)")
                } footer: {
                    Text("Local poll ≈ every 15s while the app is awake. Closed-app updates come from Vercel cron + APNs (see server logs).")
                }
                .listRowBackground(ShellTheme.cardBackground)
            }
            .scrollContentBackground(.hidden)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var apnsEnvironmentLabel: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    private func kindColor(_ kind: LiveActivityDebugTraceStore.Entry.Kind) -> Color {
        switch kind {
        case .sessionStart: return .lime
        case .sessionEnd: return .orange
        case .localRefresh: return .cyan
        case .pushRegister: return .mint
        case .pushUnregister: return .secondary
        case .lifecycle: return .secondary
        }
    }
}
#endif
