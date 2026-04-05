import SwiftUI

// MARK: - Plan Trip View (main user flow: from → to → results)
struct PlannerView: View {
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var stopsVM   = StopsViewModel()
    @StateObject private var journeyVM = JourneyViewModel()

    @State private var fromStop: Stop? = nil
    @State private var toStop:   Stop? = nil
    @State private var travelDate = Date()
    @State private var showFromPicker = false
    @State private var showToPicker   = false
    @State private var timePreference: JourneyViewModel.TimePreference = .departAt
    @State private var modeFilter: JourneyViewModel.ModeFilter = .all
    @State private var accessibleOnly = false

    var canSearch: Bool {
        guard let fromStop, let toStop else { return false }
        return fromStop.stopCode != toStop.stopCode
    }

    private var searchOptions: JourneyViewModel.SearchOptions {
        JourneyViewModel.SearchOptions(
            timePreference: timePreference,
            modeFilter: modeFilter,
            accessibleOnly: accessibleOnly
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // ─── Journey Input Card ───
                    VStack(spacing: 0) {
                        StopSelectorRow(
                            icon: "circle.fill",
                            iconColor: Color("GOGreen"),
                            label: "FROM",
                            placeholder: "Select departure stop",
                            selected: fromStop
                        ) {
                            showFromPicker = true
                        }

                        HStack {
                            Spacer().frame(width: 54)
                            Rectangle()
                                .fill(Color(UIColor.systemGray4))
                                .frame(width: 1, height: 24)
                            Spacer()
                            // Swap button
                            Button {
                                let tmp = fromStop
                                fromStop = toStop
                                toStop   = tmp
                                journeyVM.reset()
                            } label: {
                                Image(systemName: "arrow.up.arrow.down.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(Color("GOGreen"))
                            }
                            .padding(.trailing, 18)
                        }

                        Divider().padding(.leading, 54)

                        StopSelectorRow(
                            icon: "mappin.circle.fill",
                            iconColor: .red,
                            label: "TO",
                            placeholder: "Select destination stop",
                            selected: toStop
                        ) {
                            showToPicker = true
                        }
                    }
                    .background(Color(UIColor.systemBackground))
                    .cornerRadius(16)
                    .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 2)
                    .padding(.horizontal, 16)

                    // ─── Trip Intent (GO-style flow) ───
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Trip time", systemImage: "clock.arrow.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.leading, 4)

                        Picker("Trip time preference", selection: $timePreference) {
                            ForEach(JourneyViewModel.TimePreference.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(6)
                        .background(Color(UIColor.systemBackground))
                        .cornerRadius(12)
                    }
                    .padding(.horizontal, 16)

                    // ─── Date & Time Picker ───
                    VStack(alignment: .leading, spacing: 8) {
                        Label("When are you travelling?", systemImage: "clock")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.leading, 4)

                        DatePicker("Travel Date", selection: $travelDate,
                                   in: Date()...,
                                   displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.compact)
                            .labelsHidden()
                            .tint(Color("GOGreen"))
                            .padding()
                            .background(Color(UIColor.systemBackground))
                            .cornerRadius(14)
                            .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
                    }
                    .padding(.horizontal, 16)

                    // ─── Filters (GO-style chips) ───
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Filter trips", systemImage: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                            .padding(.leading, 4)

                        HStack(spacing: 8) {
                            ForEach(JourneyViewModel.ModeFilter.allCases) { mode in
                                Button {
                                    modeFilter = mode
                                } label: {
                                    Text(mode.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(modeFilter == mode ? .white : .primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(modeFilter == mode ? Color("GOGreen") : Color(UIColor.systemBackground))
                                        .clipShape(Capsule())
                                }
                            }
                        }

                        Toggle(isOn: $accessibleOnly) {
                            Label("Accessible trips only", systemImage: "figure.roll")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .toggleStyle(.switch)
                        .tint(Color("GOGreen"))
                        .padding(12)
                        .background(Color(UIColor.systemBackground))
                        .cornerRadius(12)
                    }
                    .padding(.horizontal, 16)

                    // ─── Search Button ───
                    Button {
                        guard let from = fromStop, let to = toStop else { return }
                        Task {
                            await journeyVM.searchJourney(
                                from: from,
                                to: to,
                                date: travelDate,
                                options: searchOptions
                            )
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if journeyVM.isLoading {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "magnifyingglass")
                            }
                            Text(journeyVM.isLoading ? "Searching..." : "Find Trips")
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(canSearch ? Color("GOGreen") : Color(UIColor.systemGray3))
                        .cornerRadius(16)
                        .shadow(color: canSearch ? Color("GOGreen").opacity(0.4) : .clear,
                                radius: 8, x: 0, y: 4)
                    }
                    .disabled(!canSearch || journeyVM.isLoading)
                    .padding(.horizontal, 16)
                    .animation(.easeInOut(duration: 0.2), value: canSearch)

                    // ─── Results ───
                    if journeyVM.hasSearched {
                        if let from = fromStop, let to = toStop {
                            JourneyResultsSection(
                                from: from,
                                to: to,
                                date: travelDate,
                                timePreference: timePreference,
                                results: journeyVM.journeyResults,
                                isLoading: journeyVM.isLoading,
                                error: journeyVM.error
                            )
                        }
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 32)
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Plan Your Trip")
            .navigationBarTitleDisplayMode(.large)
            // From picker sheet
            .sheet(isPresented: $showFromPicker) {
                StopPickerSheet(title: "From", stops: stopsVM.stops, selected: $fromStop) {
                    journeyVM.reset()
                }
            }
            // To picker sheet
            .sheet(isPresented: $showToPicker) {
                StopPickerSheet(title: "To", stops: stopsVM.stops, selected: $toStop) {
                    journeyVM.reset()
                }
            }
        }
        .onChange(of: timePreference) { _, _ in
            rerunSearchIfNeeded()
        }
        .onChange(of: modeFilter) { _, _ in
            rerunSearchIfNeeded()
        }
        .onChange(of: accessibleOnly) { _, _ in
            rerunSearchIfNeeded()
        }
        .onChange(of: travelDate) { _, _ in
            rerunSearchIfNeeded()
        }
        .task { await stopsVM.loadStops() }
    }

    private func rerunSearchIfNeeded() {
        guard journeyVM.hasSearched,
              let from = fromStop,
              let to = toStop,
              canSearch,
              !journeyVM.isLoading else { return }
        Task {
            await journeyVM.searchJourney(
                from: from,
                to: to,
                date: travelDate,
                options: searchOptions
            )
        }
    }
}

// MARK: - Stop Selector Row
struct StopSelectorRow: View {
    let icon:        String
    let iconColor:   Color
    let label:       String
    let placeholder: String
    let selected:    Stop?
    let onTap:       () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(iconColor)
                    .frame(width: 30)
                    .padding(.leading, 16)

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text(selected?.displayName ?? placeholder)
                        .font(.system(size: 16, weight: selected != nil ? .semibold : .regular))
                        .foregroundColor(selected != nil ? .primary : .secondary)
                }
                .padding(.vertical, 16)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.trailing, 16)
            }
        }
    }
}

// MARK: - Journey Results Section
struct JourneyResultsSection: View {
    let from:    Stop
    let to:      Stop
    let date:    Date
    let timePreference: JourneyViewModel.TimePreference
    let results: [JourneyViewModel.JourneyOption]
    let isLoading: Bool
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RESULTS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                    Text("\(from.displayName) → \(to.displayName)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    if !isLoading {
                        Text("\(results.count) option" + (results.count == 1 ? "" : "s"))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(timePreference.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 20)

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(Color("GOGreen"))
                    Text("Loading trip options...")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else if let error {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.orange)
                    Text("Couldn’t load trips")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else if results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text("No trips found")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("Try a different date or time")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                ForEach(results) { option in
                    JourneyOptionCard(option: option)
                        .padding(.horizontal, 16)
                }
            }
        }
    }
}

// MARK: - Journey Option Card
struct JourneyOptionCard: View {
    @EnvironmentObject private var settings: AppSettings
    let option: JourneyViewModel.JourneyOption

    var lineColor: Color {
        Color(hex: GOLine.find(code: option.lineCode)?.color ?? "#00853F")
    }

    private var modeIcon: String {
        if option.includesTrain && !option.includesBus {
            return "train.side.front.car"
        }
        if option.includesBus && !option.includesTrain {
            return "bus.fill"
        }
        return "arrow.triangle.branch"
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 0) {
                // Depart
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.departDate.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: 22, weight: .black, design: .monospaced))
                        .foregroundColor(.primary)
                    Text("Depart")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                // Journey line
                VStack(spacing: 4) {
                    Text(option.duration)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(lineColor)
                    HStack(spacing: 0) {
                        Rectangle().fill(lineColor.opacity(0.3)).frame(height: 1.5)
                        Image(systemName: modeIcon)
                            .font(.system(size: 12))
                            .foregroundColor(lineColor)
                            .padding(.horizontal, 5)
                        Rectangle().fill(lineColor.opacity(0.3)).frame(height: 1.5)
                    }
                    Text(option.transfers)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(width: 90)

                Spacer()

                // Arrive
                VStack(alignment: .trailing, spacing: 3) {
                    Text(option.arriveDate.formattedTransitTime(using: settings.timeFormat))
                        .font(.system(size: 22, weight: .black, design: .monospaced))
                        .foregroundColor(.primary)
                    Text("Arrive")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            // Meta row
            HStack(spacing: 8) {
                Text(option.lineCode)
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(lineColor)
                    .cornerRadius(5)

                if option.isAccessible {
                    Label("Accessible", systemImage: "figure.roll")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Color("GOGreen"))
                }

                if let plt = option.platform {
                    HStack(spacing: 4) {
                        Image(systemName: "signpost.right.fill")
                            .font(.system(size: 10))
                        VStack(spacing: 0) {
                            Text("PLATFORM")
                                .font(.system(size: 7, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary)
                            Text(plt)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundColor(lineColor)
                        }
                    }
                    .foregroundColor(lineColor)
                }

                Spacer()

                Text(option.legSummary)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(18)
        .background(Color(UIColor.systemBackground))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(lineColor.opacity(0.25), lineWidth: 1.5)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Stop Picker Sheet
struct StopPickerSheet: View {
    let title:       String
    let stops:       [Stop]
    @Binding var selected: Stop?
    var onSelect:    (() -> Void)? = nil
    @Environment(\.dismiss) var dismiss
    @State private var searchText = ""

    var filtered: [Stop] {
        if searchText.isEmpty { return stops }
        return stops.filter {
            $0.displayName.localizedCaseInsensitiveContains(searchText) ||
            ($0.stopCode?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { stop in
                Button {
                    selected = stop
                    onSelect?()
                    dismiss()
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(selected?.stopCode == stop.stopCode
                                      ? Color("GOGreen")
                                      : Color("GOGreen").opacity(0.10))
                                .frame(width: 40, height: 40)
                            Image(systemName: selected?.stopCode == stop.stopCode ? "checkmark" : "tram.fill")
                                .font(.system(size: selected?.stopCode == stop.stopCode ? 14 : 16))
                                .foregroundColor(selected?.stopCode == stop.stopCode ? .white : Color("GOGreen"))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(stop.displayName)
                                .font(.system(size: 15, weight: selected?.stopCode == stop.stopCode ? .bold : .semibold))
                                .foregroundColor(.primary)
                            if let code = stop.stopCode {
                                Text("Stop \(code)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Spacer()

                        if selected?.stopCode == stop.stopCode {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(Color("GOGreen"))
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color(UIColor.systemBackground))
                .listRowSeparatorTint(Color(UIColor.systemGray5))
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Search stations & stops...")
            .navigationTitle(title + " Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { dismiss() }) {
                        ZStack {
                            Capsule()
                                .fill(Color("GOGreen"))
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .opacity(0.25)
                            Text("Done")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white.opacity(0.5))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                        }
                        .fixedSize()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
    }
}
