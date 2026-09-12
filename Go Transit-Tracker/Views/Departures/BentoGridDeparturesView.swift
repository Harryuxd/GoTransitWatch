import SwiftUI
import CoreLocation
import Combine

// MARK: - UI Option 2: iOS HIG Grey Bento Grid ("Bento Rail")
/// Designed according to Apple Human Interface Guidelines (HIG):
/// - 44x44pt minimum touch targets
/// - Semantic typography & Dynamic Type support
/// - Layered depth with semantic grouped backgrounds, borders, and materials
/// - Monochromatic palette (Crisp White/System Background, Subtle Greys, Solid Black, GO Green)
/// - Full VoiceOver & Accessibility traits
/// - Haptic feedback for tactile confidence
struct BentoGridDeparturesView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location = LocationManager()

    @State private var selectedLineFilter: String? = nil
    @State private var expandedTripId: String? = nil
    @State private var showDatePickerSheet: Bool = false

    @ScaledMetric(relativeTo: .body) private var bentoPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var bentoSpacing: CGFloat = 12

    // Popular Quick Switch Stations
    private let quickStations: [GOStation] = [
        GOStation.union,
        GOStation.station(forStopCode: "EX") ?? GOStation(stopCode: "EX", name: "Exhibition", latitude: 43.6357, longitude: -79.4193, lines: ["LW"]),
        GOStation.station(forStopCode: "PO") ?? GOStation(stopCode: "PO", name: "Port Credit GO", latitude: 43.5520, longitude: -79.5833, lines: ["LW"]),
        GOStation.station(forStopCode: "OA") ?? GOStation(stopCode: "OA", name: "Oakville", latitude: 43.4499, longitude: -79.6789, lines: ["LW"]),
        GOStation.station(forStopCode: "BU") ?? GOStation(stopCode: "BU", name: "Burlington", latitude: 43.3498, longitude: -79.7994, lines: ["LW"]),
        GOStation.station(forStopCode: "PI") ?? GOStation(stopCode: "PI", name: "Pickering", latitude: 43.8337, longitude: -79.0793, lines: ["LE"]),
        GOStation.station(forStopCode: "OS") ?? GOStation(stopCode: "OS", name: "Oshawa", latitude: 43.8924, longitude: -78.8547, lines: ["LE"]),
        GOStation.station(forStopCode: "BL") ?? GOStation(stopCode: "BL", name: "Bloor GO", latitude: 43.6596, longitude: -79.4523, lines: ["KI"]),
        GOStation.station(forStopCode: "BE") ?? GOStation(stopCode: "BE", name: "Bramalea GO", latitude: 43.7050, longitude: -79.7143, lines: ["KI"]),
    ]

    private var filteredTrips: [GoViewModel.GoTrip] {
        if let selectedLineFilter {
            return viewModel.trips.filter { $0.lineCode == selectedLineFilter }
        }
        return viewModel.trips
    }

    private var nextTrip: GoViewModel.GoTrip? {
        filteredTrips.first { $0.departDate >= Date().addingTimeInterval(-120) } ?? filteredTrips.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: bentoSpacing) {
                    // 1. Navigation Status Pill Bar
                    statusPillHeader

                    // 2. Bento Card A: Route Selector
                    bentoRouteSelectorCard

                    // 3. Bento Split: Next Train Countdown & Track/Platform
                    if let next = nextTrip {
                        bentoSplitHero(trip: next)
                    }

                    // 4. Bento Corridor Filter Chips
                    bentoCorridorBar

                    // 5. Bento Departures List
                    bentoDeparturesSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .padding(.bottom, 24)
            }
            .background(Color(UIColor.systemBackground).ignoresSafeArea())
            .navigationTitle("Bento Grid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        triggerSelectionHaptic()
                        showDatePickerSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "calendar")
                                .font(.system(size: 13, weight: .semibold))
                            Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                        }
                        .foregroundColor(Color(UIColor.label))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(UIColor.secondarySystemBackground), in: Capsule())
                        .overlay(Capsule().stroke(Color(UIColor.separator).opacity(0.4), lineWidth: 1))
                    }
                    .accessibilityLabel("Select Date, currently \(viewModel.selectedServiceDate.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            .refreshable {
                await viewModel.loadTrips()
            }
            .sheet(isPresented: $viewModel.showFromPicker) {
                StationPickerSheet(
                    title: "Origin Station",
                    currentCode: viewModel.fromStation.stopCode,
                    location: location,
                    excludeCode: viewModel.toStation.stopCode,
                    lineScopeCode: selectedLineFilter,
                    onSelect: { station in
                        triggerSelectionHaptic()
                        viewModel.selectFrom(station)
                    }
                )
            }
            .sheet(isPresented: $viewModel.showToPicker) {
                StationPickerSheet(
                    title: "Destination Station",
                    currentCode: viewModel.toStation.stopCode,
                    location: location,
                    excludeCode: viewModel.fromStation.stopCode,
                    lineScopeCode: selectedLineFilter,
                    onSelect: { station in
                        triggerSelectionHaptic()
                        viewModel.selectTo(station)
                    }
                )
            }
            .sheet(isPresented: $showDatePickerSheet) {
                ServiceDatePickerSheet(
                    selectedDate: viewModel.selectedServiceDate,
                    onSelect: { date in
                        triggerSelectionHaptic()
                        viewModel.selectedServiceDate = date
                        Task { await viewModel.loadTrips() }
                    }
                )
            }
            .task {
                if viewModel.trips.isEmpty {
                    await viewModel.loadTrips()
                }
            }
        }
    }

    // MARK: - Status Pill Header
    private var statusPillHeader: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color("GOGreen"))
                    .frame(width: 8, height: 8)

                Text("LIVE RAIL BENTO")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(UIColor.label))
                    .tracking(0.8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(UIColor.secondarySystemBackground), in: Capsule())
            .overlay(Capsule().stroke(Color(UIColor.separator).opacity(0.3), lineWidth: 1))

            Spacer()

            if viewModel.isLoading {
                ProgressView()
                    .controlSize(.small)
            } else if let updated = viewModel.lastUpdated {
                Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color(UIColor.secondaryLabel))
            }
        }
    }

    // MARK: - Bento Route Selector Card
    private var bentoRouteSelectorCard: some View {
        VStack(spacing: 0) {
            // Origin Row (44pt minimum touch target)
            Button {
                triggerSelectionHaptic()
                viewModel.showFromPicker = true
            } label: {
                HStack(spacing: 12) {
                    Text(viewModel.fromStation.stopCode)
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.systemBackground))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color(UIColor.label), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("FROM ORIGIN")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                            .tracking(0.8)

                        Text(viewModel.fromStation.displayName)
                            .font(.headline)
                            .foregroundColor(Color(UIColor.label))
                            .lineLimit(1)
                    }

                    Spacer()

                    if let dist = location.userLocation.flatMap({ viewModel.fromStation.distanceString(from: $0) }) {
                        Label(dist, systemImage: "location.fill")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(Color(UIColor.secondaryLabel))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(UIColor.tertiarySystemBackground), in: Capsule())
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Origin station: \(viewModel.fromStation.displayName)")
            .accessibilityHint("Double tap to change origin station")

            // Divider & Swap Action
            HStack(spacing: 8) {
                Rectangle()
                    .fill(Color(UIColor.separator).opacity(0.35))
                    .frame(height: 1)

                Button {
                    triggerImpactHaptic()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                        viewModel.swapStations()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 11, weight: .bold))
                        Text("SWAP")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                    }
                    .foregroundColor(Color(UIColor.label))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(UIColor.systemBackground), in: Capsule())
                    .overlay(Capsule().stroke(Color(UIColor.separator).opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .frame(minWidth: 44, minHeight: 36)
                .accessibilityLabel("Swap origin and destination")
                .accessibilityHint("Swaps \(viewModel.fromStation.displayName) and \(viewModel.toStation.displayName)")

                Rectangle()
                    .fill(Color(UIColor.separator).opacity(0.35))
                    .frame(height: 1)
            }
            .padding(.horizontal, 14)

            // Destination Row (44pt minimum touch target)
            Button {
                triggerSelectionHaptic()
                viewModel.showToPicker = true
            } label: {
                HStack(spacing: 12) {
                    Text(viewModel.toStation.stopCode)
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.label))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color(UIColor.systemBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color(UIColor.separator).opacity(0.5), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("TO DESTINATION")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(Color(UIColor.secondaryLabel))
                            .tracking(0.8)

                        Text(viewModel.toStation.displayName)
                            .font(.headline)
                            .foregroundColor(Color(UIColor.label))
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Destination station: \(viewModel.toStation.displayName)")
            .accessibilityHint("Double tap to change destination station")

            // Quick Station Chips Carousel
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                    .background(Color(UIColor.separator).opacity(0.3))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(quickStations) { station in
                            let isSelected = (station.stopCode == viewModel.toStation.stopCode)
                            let isOrigin = (station.stopCode == viewModel.fromStation.stopCode)

                            Button {
                                guard !isOrigin else { return }
                                triggerSelectionHaptic()
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    viewModel.selectTo(station)
                                }
                            } label: {
                                Text(station.displayName)
                                    .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                                    .foregroundColor(isSelected ? Color(UIColor.systemBackground) : (isOrigin ? Color(UIColor.tertiaryLabel) : Color(UIColor.label)))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .frame(minHeight: 34)
                                    .background(
                                        isSelected ? Color(UIColor.label) : Color(UIColor.systemBackground),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().stroke(
                                            isSelected ? Color.clear : Color(UIColor.separator).opacity(0.4),
                                            lineWidth: 1
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(isOrigin)
                            .accessibilityLabel("Set destination to \(station.displayName)")
                            .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Bento 2-Column Split Hero
    private func bentoSplitHero(trip: GoViewModel.GoTrip) -> some View {
        let diffMinutes = max(0, Int(trip.departDate.timeIntervalSince(Date()) / 60))

        return HStack(spacing: bentoSpacing) {
            // Box 1: Next Train Countdown Tile (High-contrast solid block)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Circle()
                        .fill(Color("GOGreen"))
                        .frame(width: 7, height: 7)

                    Text("NEXT TRAIN")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(Color("GOGreen"))
                        .tracking(1)

                    Spacer()

                    Text(trip.lineCode ?? "GO")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.systemBackground))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(UIColor.systemBackground).opacity(0.2), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 2) {
                    Text(diffMinutes == 0 ? "NOW" : "\(diffMinutes) MIN")
                        .font(.system(size: 26, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.systemBackground))

                    Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(UIColor.systemBackground).opacity(0.8))
                }

                Spacer(minLength: 0)

                // Status Badge
                Text(trip.status == .delayed ? (trip.statusDetail?.uppercased() ?? "DELAY") : "ON TIME")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundColor(trip.status == .delayed ? .white : Color(UIColor.systemBackground))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        trip.status == .delayed ? Color.red : Color("GOGreen"),
                        in: Capsule()
                    )
            }
            .padding(bentoPadding)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
            .background(Color(UIColor.label))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Next train departs in \(diffMinutes) minutes at \(trip.departDate.formatted(date: .omitted, time: .shortened)), status \(trip.status == .delayed ? "Delayed" : "On Time")")

            // Box 2: Platform & Track Information Tile (Secondary Grey Block)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("PLATFORM")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.secondaryLabel))
                        .tracking(1)

                    Spacer()

                    if trip.isExpress {
                        Text("EXP")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundColor(Color(UIColor.systemBackground))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color(UIColor.label), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }

                Spacer(minLength: 0)

                if let plat = trip.platform, !plat.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plat)
                            .font(.system(size: 28, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))

                        Text("CONFIRMED")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                    }
                } else if let pred = trip.likelyPlatform {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("~\(pred)")
                            .font(.system(size: 24, weight: .black, design: .monospaced))
                            .foregroundColor(Color(UIColor.label))

                        Text("ESTIMATED")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(UIColor.secondaryLabel))
                    }
                } else {
                    Text("TBD")
                        .font(.system(size: 24, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Text("DURATION")
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.secondaryLabel))

                    Text(trip.duration)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(UIColor.label))
                }
            }
            .padding(bentoPadding)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
            .background(Color(UIColor.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Platform \(trip.platform ?? trip.likelyPlatform ?? "To be determined"), duration \(trip.duration)")
        }
    }

    // MARK: - Bento Corridor Filter Bar
    private var bentoCorridorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    triggerSelectionHaptic()
                    withAnimation { selectedLineFilter = nil }
                } label: {
                    Text("ALL LINES")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundColor(selectedLineFilter == nil ? Color(UIColor.systemBackground) : Color(UIColor.label))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(minHeight: 36)
                        .background(
                            selectedLineFilter == nil ? Color(UIColor.label) : Color(UIColor.secondarySystemBackground),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                selectedLineFilter == nil ? Color.clear : Color(UIColor.separator).opacity(0.35),
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter by all lines")
                .accessibilityAddTraits(selectedLineFilter == nil ? [.isSelected, .isButton] : [.isButton])

                ForEach(GOLine.all, id: \.code) { line in
                    let isSelected = selectedLineFilter == line.code

                    Button {
                        triggerSelectionHaptic()
                        withAnimation {
                            selectedLineFilter = isSelected ? nil : line.code
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isSelected ? Color("GOGreen") : Color(UIColor.label))
                                .frame(width: 6, height: 6)

                            Text(line.shortName)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundColor(isSelected ? Color(UIColor.systemBackground) : Color(UIColor.label))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .frame(minHeight: 36)
                        .background(
                            isSelected ? Color(UIColor.label) : Color(UIColor.secondarySystemBackground),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                isSelected ? Color.clear : Color(UIColor.separator).opacity(0.35),
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Filter by \(line.name) line")
                    .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Bento Departures Section
    private var bentoDeparturesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("TIMETABLE FEED (\(filteredTrips.count))")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundColor(Color(UIColor.secondaryLabel))
                    .tracking(1)

                Spacer()
            }
            .padding(.top, 4)

            if filteredTrips.isEmpty && !viewModel.isLoading {
                VStack(spacing: 10) {
                    Image(systemName: "tram.fill.tunnel")
                        .font(.system(size: 36))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                        .padding(.top, 16)

                    Text("NO SCHEDULED SERVICES")
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(Color(UIColor.label))

                    Text("Please adjust your station route or select a different date.")
                        .font(.subheadline)
                        .foregroundColor(Color(UIColor.secondaryLabel))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(filteredTrips) { trip in
                        BentoTripTile(
                            trip: trip,
                            isExpanded: expandedTripId == trip.id,
                            onToggle: {
                                triggerImpactHaptic()
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    expandedTripId = (expandedTripId == trip.id) ? nil : trip.id
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Haptic Helpers
    private func triggerSelectionHaptic() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func triggerImpactHaptic() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

// MARK: - Bento Trip Tile (HIG Compliant)
private struct BentoTripTile: View {
    let trip: GoViewModel.GoTrip
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    // Departure Time Column
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 16, weight: .black, design: .monospaced))
                            .foregroundColor(Color(UIColor.label))

                        Text("ETA \(trip.arrivalDate.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(UIColor.secondaryLabel))
                    }
                    .frame(width: 95, alignment: .leading)

                    // Line & Route
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(trip.lineCode ?? "GO")
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundColor(Color(UIColor.systemBackground))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(UIColor.label), in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                            Text(trip.lineName ?? "GO Train")
                                .font(.headline)
                                .foregroundColor(Color(UIColor.label))
                                .lineLimit(1)
                        }

                        if let stops = trip.timelineStops, !stops.isEmpty {
                            Text("\(stops.count) STOPS • \(trip.duration)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(UIColor.secondaryLabel))
                        }
                    }

                    Spacer()

                    // Platform
                    if let plat = trip.platform, !plat.isEmpty {
                        Text("PL \(plat)")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color("GOGreen").opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else if let pred = trip.likelyPlatform {
                        Text("PL ~\(pred)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(UIColor.label))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(Color(UIColor.systemBackground), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color(UIColor.separator).opacity(0.4), lineWidth: 1)
                            )
                    }

                    // Status
                    Text(trip.status == .delayed ? (trip.statusDetail?.uppercased() ?? "DELAY") : "ON TIME")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(trip.status == .delayed ? .red : Color("GOGreen"))

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(UIColor.tertiaryLabel))
                }
                .padding(14)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Train at \(trip.departDate.formatted(date: .omitted, time: .shortened)), arriving \(trip.arrivalDate.formatted(date: .omitted, time: .shortened)), platform \(trip.platform ?? "TBD"), \(trip.status == .delayed ? "Delayed" : "On Time")")
            .accessibilityHint("Double tap to \(isExpanded ? "collapse" : "expand") stopping details")

            // Expanded Timeline
            if isExpanded, let stops = trip.timelineStops, !stops.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                        .background(Color(UIColor.separator).opacity(0.3))

                    Text("STATION TIMINGS")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(Color("GOGreen"))
                        .padding(.top, 2)

                    ForEach(stops) { stop in
                        HStack {
                            Circle()
                                .fill(stop.isPassed ? Color(UIColor.tertiaryLabel) : Color("GOGreen"))
                                .frame(width: 6, height: 6)

                            Text(stop.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(stop.isPassed ? Color(UIColor.secondaryLabel) : Color(UIColor.label))

                            Spacer()

                            Text(stop.time.formatted(date: .omitted, time: .shortened))
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color(UIColor.secondaryLabel))
                        }
                    }
                }
                .padding(14)
                .background(Color(UIColor.systemBackground))
            }
        }
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 1)
        )
    }
}
