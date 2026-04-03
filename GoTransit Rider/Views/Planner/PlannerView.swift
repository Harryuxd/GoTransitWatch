import SwiftUI

// MARK: - Plan Trip View (main user flow: from → to → results)
struct PlannerView: View {
    @StateObject private var stopsVM   = StopsViewModel()
    @StateObject private var journeyVM = JourneyViewModel()

    @State private var fromStop: Stop? = nil
    @State private var toStop:   Stop? = nil
    @State private var travelDate = Date()
    @State private var showFromPicker = false
    @State private var showToPicker   = false

    var canSearch: Bool { fromStop != nil && toStop != nil }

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

                    // ─── Date & Time Picker ───
                    VStack(alignment: .leading, spacing: 8) {
                        Label("When are you travelling?", systemImage: "calendar.clock")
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

                    // ─── Search Button ───
                    Button {
                        guard let from = fromStop, let to = toStop else { return }
                        Task { await journeyVM.searchJourney(from: from, to: to, date: travelDate) }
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
                                results: journeyVM.journeyResults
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
        .task { await stopsVM.loadStops() }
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
    let results: [JourneyViewModel.JourneyOption]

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
                }
                Spacer()
                Text(date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 20)

            if results.isEmpty {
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
    let option: JourneyViewModel.JourneyOption

    var lineColor: Color {
        Color(hex: GOLine.find(code: option.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 0) {
                // Depart
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.departTime)
                        .font(.system(size: 26, weight: .black, design: .monospaced))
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
                    HStack(spacing: 2) {
                        Rectangle().fill(lineColor).frame(height: 2)
                        Image(systemName: "train.side.front.car")
                            .font(.system(size: 12))
                            .foregroundColor(lineColor)
                        Rectangle().fill(lineColor).frame(height: 2)
                    }
                    Text(option.transfers)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(width: 90)

                Spacer()

                // Arrive
                VStack(alignment: .trailing, spacing: 3) {
                    Text(option.arriveTime)
                        .font(.system(size: 26, weight: .black, design: .monospaced))
                        .foregroundColor(.primary)
                    Text("Arrive")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            // Platform info
            HStack(spacing: 8) {
                Text(option.lineCode)
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(lineColor)
                    .cornerRadius(5)

                if let plt = option.platform {
                    Label("Platform \(plt)", systemImage: "signpost.right.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(lineColor)
                }

                Spacer()

                // Book / see details hint
                Text("Tap for details")
                    .font(.caption2)
                    .foregroundColor(.secondary)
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
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundColor(Color("GOGreen"))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(stop.displayName)
                                .font(.system(size: 15, weight: .semibold))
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
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Search stations & stops...")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(Color("GOGreen"))
                }
            }
        }
    }
}
