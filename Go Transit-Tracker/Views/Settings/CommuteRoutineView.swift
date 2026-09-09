//
//  CommuteRoutineView.swift
//  Go Transit-Tracker
//
//  Shared commute editor (route + departure window + weekdays + lead) plus
//  Settings management. Onboarding splits route and schedule onto two pages.
//

import SwiftUI
import UserNotifications

// MARK: - Shared editor fields

/// Which blocks of the commute editor to show (onboarding splits route vs schedule).
enum CommuteRoutineEditorSection: Equatable {
    case route
    case schedule
    case all
}

struct CommuteRoutineEditorFields: View {
    @EnvironmentObject private var settings: AppSettings
    @Binding var draft: CommuteRoutineDraft
    @ObservedObject private var stationCatalog = StationCatalog.shared
    var section: CommuteRoutineEditorSection = .all
    /// Which side of the window is being edited in the Calm-style time sheet.
    @State private var editingBound: CommuteWindowBound?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if section == .route || section == .all {
                routePickers
            }

            if section == .schedule || section == .all {
                scheduleCard

                if settings.hasCompletedOnboarding {
                    Toggle(isOn: $draft.autoTrack) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Auto-track train")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Starts tracking and a Live Activity when your commute fires.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color.paper.opacity(0.55))
                        }
                    }
                    .tint(Color.lime)
                    .padding(.horizontal, 4)
                }
            }
        }
        .sheet(item: $editingBound) { bound in
            CommuteTimeWheelSheet(
                title: bound == .start ? "Window starts" : "Window ends",
                selection: bound == .start ? windowStartBinding : windowEndBinding
            )
            .presentationDetents([.height(340)])
            .presentationDragIndicator(.visible)
        }
    }

    /// Calm / Hatch-inspired card: summary time chips, day circles, lead chips.
    private var scheduleCard: some View {
        VStack(alignment: .center, spacing: 28) {
            VStack(spacing: 16) {
                Text("Departure window")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.45))

                HStack(spacing: 12) {
                    commuteTimeChip(
                        label: "From",
                        date: draft.windowStart,
                        bound: .start
                    )
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.paper.opacity(0.35))
                    commuteTimeChip(
                        label: "To",
                        date: draft.windowEnd,
                        bound: .end
                    )
                }
            }

            VStack(spacing: 14) {
                Text("Days")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.45))
                weekdayPills
            }

            VStack(spacing: 14) {
                Text("Remind me")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.45))
                leadMinuteChips
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.elevatedInk)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.paper.opacity(0.08), lineWidth: 1)
        }
    }

    private func commuteTimeChip(label: String, date: Date, bound: CommuteWindowBound) -> some View {
        Button {
            editingBound = bound
        } label: {
            VStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.45))
                Text(date.formattedTransitTime(using: settings.timeFormat))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.paper.opacity(0.10))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(date.formattedTransitTime(using: settings.timeFormat))")
        .accessibilityHint("Double tap to change")
    }

    private var leadMinuteChips: some View {
        HStack(spacing: 10) {
            ForEach(CommuteLeadMinutes.allCases) { option in
                let isOn = draft.leadMinutes == option.rawValue
                Button {
                    draft.leadMinutes = option.rawValue
                } label: {
                    Text(option.label)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(isOn ? Color.ink : Color.paper.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(isOn ? Color.lime : Color.ink.opacity(0.45))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// Writing start bumps end forward when the range would invert.
    private var windowStartBinding: Binding<Date> {
        Binding(
            get: { draft.windowStart },
            set: { newValue in
                draft.windowStart = newValue
                draft.normalizeWindow()
            }
        )
    }

    private var windowEndBinding: Binding<Date> {
        Binding(
            get: { draft.windowEnd },
            set: { newValue in
                draft.windowEnd = newValue
                draft.normalizeWindow()
            }
        )
    }

    private var routePickers: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("From")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.55))

                Picker("From station", selection: fromSelection) {
                    ForEach(allStations) { station in
                        Text(station.contextMenuName)
                            .tag(station.stopCode)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 120)
                .clipped()
                .accessibilityLabel("From station")
            }

            HStack {
                Spacer()
                Image(systemName: "arrow.down")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.paper.opacity(0.45))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("To")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.55))

                Picker("To station", selection: toSelection) {
                    ForEach(toStations) { station in
                        Text(station.contextMenuName)
                            .tag(station.stopCode)
                    }
                }
                .pickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 120)
                .clipped()
                .accessibilityLabel("To station")
            }
        }
        .onAppear {
            alignToStationAfterFromChange()
        }
    }

    private var allStations: [GOStation] {
        sortedStations(stationCatalog.stations)
    }

    private var toStations: [GOStation] {
        sortedStations(
            stationCatalog.stations.filter { station in
                guard station.stopCode != draft.fromStation.stopCode else { return false }
                if let primaryLine = GORouteLineAlignment.primaryLine(for: draft.fromStation) {
                    return GORouteLineAlignment.stationServesLine(station, lineCode: primaryLine)
                }
                return !GORouteLineAlignment.sharedLines(between: draft.fromStation, and: station).isEmpty
            }
        )
    }

    private var fromSelection: Binding<String> {
        Binding(
            get: { draft.fromStation.stopCode },
            set: { code in
                guard let station = station(for: code) else { return }
                draft.fromStation = station
                alignToStationAfterFromChange()
            }
        )
    }

    private var toSelection: Binding<String> {
        Binding(
            get: { draft.toStation.stopCode },
            set: { code in
                guard let station = station(for: code) else { return }
                draft.toStation = station
            }
        )
    }

    private func station(for code: String) -> GOStation? {
        stationCatalog.stations.first { $0.stopCode == code }
            ?? GOStation.station(forStopCode: code)
    }

    private func sortedStations(_ stations: [GOStation]) -> [GOStation] {
        stations.sorted { lhs, rhs in
            if lhs.stopCode == "UN" { return true }
            if rhs.stopCode == "UN" { return false }
            return lhs.contextMenuName.localizedCaseInsensitiveCompare(rhs.contextMenuName) == .orderedAscending
        }
    }

    private func alignToStationAfterFromChange() {
        let destinations = toStations
        if destinations.contains(where: { $0.stopCode == draft.toStation.stopCode }) {
            return
        }
        if let line = GORouteLineAlignment.effectiveLine(
            from: draft.fromStation,
            to: draft.toStation,
            selectedLineCode: nil
        ) {
            draft.toStation = GORouteLineAlignment.defaultToStation(forFrom: draft.fromStation, onLine: line)
        } else if let fallback = destinations.first {
            draft.toStation = fallback
        }
    }

    private var weekdayPills: some View {
        HStack(spacing: 6) {
            ForEach(CommuteWeekday.allCases) { day in
                let isOn = draft.weekdays.contains(day.rawValue)
                Button {
                    if isOn {
                        // Keep at least one weekday selected.
                        guard draft.weekdays.count > 1 else { return }
                        draft.weekdays.remove(day.rawValue)
                    } else {
                        draft.weekdays.insert(day.rawValue)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(isOn ? Color.lime : Color.clear)
                        Circle()
                            .stroke(isOn ? Color.lime : Color.paper.opacity(0.28), lineWidth: 1.5)
                        Text(day.shortLabel)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(isOn ? Color.ink : Color.paper.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.accessibilityLabel)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// Which side of the departure window the sheet is editing.
private enum CommuteWindowBound: String, Identifiable {
    case start
    case end
    var id: String { rawValue }
}

/// Calm-style wheel sheet — edit one clock time without crowding the page.
private struct CommuteTimeWheelSheet: View {
    let title: String
    @Binding var selection: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                DatePicker(
                    title,
                    selection: $selection,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                Spacer(minLength: 0)

                Button {
                    dismiss()
                } label: {
                    Text("Set time")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.contrastTextOnLime)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Color.lime, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.paper.opacity(0.7))
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Settings

struct CommuteRoutineSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @ObservedObject private var commuteManager = CommuteRoutineManager.shared
    @Environment(\.openURL) private var openURL

    @State private var draft = CommuteRoutineDraft.initial(from: AppSettings.shared)
    @State private var notificationsDenied = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var routine: CommuteRoutine? { commuteManager.routines.first }

    var body: some View {
        Form {
            if !entitlementManager.hasAccess(to: .reminders) {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("GO Rider Pro unlocks daily commute alerts.")
                            .font(.system(size: 15, weight: .semibold))
                        Text("You can still save your usual route and window here.")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                        Button("Unlock GO Rider Pro") {
                            entitlementManager.presentPaywall(source: .commuteRoutine, bypassSessionLimit: true)
                        }
                        .font(.system(size: 15, weight: .bold))
                    }
                    .padding(.vertical, 4)
                }
            }

            if notificationsDenied {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notifications are off")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Turn on notifications to get commute reminders.")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                }
            }

            Section {
                CommuteRoutineEditorFields(draft: $draft, section: .all)
                    .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
                    .listRowBackground(Color.clear)
            } header: {
                Text("Commute")
            } footer: {
                Text("On selected weekdays we'll remind you before your departure window and open today's matching train.")
            }

            if let routine {
                Section {
                    Toggle(
                        "Commute reminders",
                        isOn: Binding(
                            get: { routine.isEnabled },
                            set: { newValue in
                                Task { await setEnabled(newValue) }
                            }
                        )
                    )
                }
            }

            Section {
                Button {
                    Task { await saveRoutine() }
                } label: {
                    HStack {
                        Spacer()
                        Text(isSaving ? "Saving…" : "Save commute")
                            .font(.system(size: 16, weight: .bold))
                        Spacer()
                    }
                }
                .disabled(isSaving || draft.weekdays.isEmpty)

                if routine != nil {
                    Button(role: .destructive) {
                        Task {
                            if let id = routine?.id {
                                await commuteManager.removeRoutine(id: id)
                                draft = CommuteRoutineDraft.initial(from: settings)
                            }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Text("Remove commute")
                            Spacer()
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Commute routine")
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .onAppear {
            refreshDraftFromRoutine()
            Task { await refreshNotificationStatus() }
        }
    }

    private func refreshDraftFromRoutine() {
        guard let routine else {
            draft = CommuteRoutineDraft.initial(from: settings)
            return
        }
        let from = GOStation.station(forStopCode: routine.fromCode) ?? .union
        let to = GOStation.station(forStopCode: routine.toCode) ?? .union
        let calendar = Calendar.current

        var startComponents = DateComponents()
        startComponents.hour = routine.windowStartHour
        startComponents.minute = routine.windowStartMinute
        let start = calendar.date(from: startComponents) ?? Date()

        var endComponents = DateComponents()
        endComponents.hour = routine.windowEndHour
        endComponents.minute = routine.windowEndMinute
        let end = calendar.date(from: endComponents) ?? start.addingTimeInterval(3600)

        draft = CommuteRoutineDraft(
            fromStation: from,
            toStation: to,
            windowStart: start,
            windowEnd: end,
            weekdays: routine.weekdays,
            leadMinutes: routine.leadMinutes,
            autoTrack: routine.autoTrack
        )
    }

    private func refreshNotificationStatus() async {
        let status = await UNUserNotificationCenter.current().notificationSettings()
        notificationsDenied = status.authorizationStatus == .denied
    }

    private func setEnabled(_ enabled: Bool) async {
        guard let routine else { return }
        do {
            try await commuteManager.setEnabled(enabled, for: routine.id)
            errorMessage = nil
        } catch CommuteRoutineError.premiumRequired {
            entitlementManager.presentPaywall(source: .commuteRoutine, bypassSessionLimit: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveRoutine() async {
        isSaving = true
        defer { isSaving = false }

        let enableIfPro = entitlementManager.hasAccess(to: .reminders)
        if let existing = routine {
            var updated = draft.makeRoutine(isEnabled: existing.isEnabled && enableIfPro)
            // Preserve identity when editing.
            updated = CommuteRoutine(
                id: existing.id,
                fromCode: updated.fromCode,
                toCode: updated.toCode,
                lineCode: updated.lineCode,
                windowStartHour: updated.windowStartHour,
                windowStartMinute: updated.windowStartMinute,
                windowEndHour: updated.windowEndHour,
                windowEndMinute: updated.windowEndMinute,
                weekdays: updated.weekdays,
                leadMinutes: updated.leadMinutes,
                autoTrack: updated.autoTrack,
                isEnabled: existing.isEnabled && enableIfPro
            )
            await commuteManager.upsertRoutine(updated)
        } else {
            await commuteManager.saveFromDraft(draft, enableIfPro: enableIfPro)
        }
        errorMessage = nil
        await refreshNotificationStatus()
    }
}
