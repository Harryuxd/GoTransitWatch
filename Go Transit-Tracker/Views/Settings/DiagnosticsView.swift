//
//  DiagnosticsView.swift
//  Go Transit-Tracker
//
//  Release-safe diagnostics viewer. Reads the persisted `DiagnosticsStore`, lets the
//  user filter by layer (API / APP / PUSH / …), and copy or share a self-contained
//  export to paste into a bug report so we can tell whether an issue is Metrolinx,
//  our app logic, or the Vercel push path.
//

import Combine
import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @State private var entries: [DiagnosticEntry] = []
    @State private var selectedCategory: DiagnosticCategory? = nil
    @State private var didCopy = false

    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var filtered: [DiagnosticEntry] {
        guard let selectedCategory else { return entries }
        return entries.filter { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(spacing: 0) {
            ShellSubpageHeader(title: "Diagnostics") {
                HStack(spacing: 8) {
                    Button(didCopy ? "Copied" : "Copy") {
                        ShellHaptics.heavyImpact()
                        UIPasteboard.general.string = DiagnosticsStore.shared.exportText()
                        didCopy = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { didCopy = false }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.accent)
                    .disabled(entries.isEmpty)

                    ShareLink(item: DiagnosticsStore.shared.exportText()) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.accent)
                    }
                    .disabled(entries.isEmpty)
                }
            }

            filterBar

            List {
                Section {
                    contextRow(label: "App", value: "\(context.appVersion) (\(context.build))")
                    contextRow(label: "Device", value: "\(context.deviceModel) · iOS \(context.osVersion)")
                    contextRow(label: "Push host", value: context.pushHost)
                    contextRow(label: "APNs", value: context.apnsEnvironment)
                } header: {
                    Text("Environment")
                }
                .listRowBackground(ShellTheme.cardBackground)

                Section {
                    if filtered.isEmpty {
                        Text(entries.isEmpty
                             ? "No events yet. Use the app (open a trip, start tracking), then return here."
                             : "No \(selectedCategory?.displayName ?? "") events captured.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filtered) { entry in
                            entryRow(entry)
                        }
                    }
                } header: {
                    HStack {
                        Text("Event log (newest first)")
                        Spacer()
                        Button(role: .destructive) {
                            ShellHaptics.heavyImpact()
                            DiagnosticsStore.shared.clear()
                            reload()
                        } label: {
                            Text("Clear").font(.caption.weight(.semibold))
                        }
                        .disabled(entries.isEmpty)
                    }
                } footer: {
                    Text("API = Metrolinx · APP = app logic · PUSH = Vercel/APNs · LA = local Live Activity poll. Closed-app push decisions live in the Vercel dashboard.")
                }
                .listRowBackground(ShellTheme.cardBackground)
            }
            .scrollContentBackground(.hidden)
        }
        .background(ShellTheme.sheetBackground)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: reload)
        .onReceive(refreshTimer) { _ in reload() }
    }

    private var context: DiagnosticsContext { DiagnosticsContext.current() }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "All", isSelected: selectedCategory == nil) { selectedCategory = nil }
                ForEach(DiagnosticCategory.allCases, id: \.self) { category in
                    chip(title: category.rawValue, isSelected: selectedCategory == category) {
                        selectedCategory = category
                    }
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 8)
        }
        .background(ShellTheme.sheetBackground)
    }

    private func chip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            ShellHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? ShellTheme.sheetBackground : ShellTheme.primaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isSelected ? ShellTheme.accent : ShellTheme.cardBackground, in: Capsule())
                .overlay { Capsule().stroke(ShellTheme.cardBorder, lineWidth: isSelected ? 0 : 1) }
        }
        .buttonStyle(.plain)
    }

    private func contextRow(label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .foregroundStyle(ShellTheme.primaryText)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
        .font(.system(size: 14))
    }

    private func entryRow(_ entry: DiagnosticEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(entry.category.rawValue)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color(for: entry.category))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(color(for: entry.category).opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                if entry.level != .info {
                    Text(entry.level.rawValue)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(entry.level == .error ? .red : .orange)
                }
                if let trip = entry.trip {
                    Text("#\(trip)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(entry.message)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
            if let detail = entry.detail, !detail.isEmpty {
                Text(detail.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " · "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 2)
    }

    private func color(for category: DiagnosticCategory) -> Color {
        switch category {
        case .api: return .cyan
        case .app: return .lime
        case .push: return .mint
        case .liveActivity: return .orange
        case .location: return .purple
        case .lifecycle: return .secondary
        }
    }

    private func reload() {
        entries = DiagnosticsStore.shared.snapshot()
    }
}
