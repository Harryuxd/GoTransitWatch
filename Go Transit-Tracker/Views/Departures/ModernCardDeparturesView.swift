import SwiftUI
import CoreLocation
import Combine

// MARK: - UI Option 1: Modern Live Card Stream ("Live Rail")
struct ModernCardDeparturesView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location = LocationManager()
    
    @State private var showDatePickerSheet = false
    @State private var selectedLineFilter: String? = nil
    @State private var expandedTripId: String? = nil
    @State private var destinationQuickTarget: Bool = true // true = tap modifies TO, false = tap modifies FROM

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

    private var nextUpcomingTrip: GoViewModel.GoTrip? {
        filteredTrips.first { $0.departDate >= Date().addingTimeInterval(-120) } ?? filteredTrips.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Header Concept Pill Badge
                    HStack {
                        Label("OPTION 1 • LIVE STREAM", systemImage: "sparkles")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(Color("GOGreen"))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color("GOGreen").opacity(0.12), in: Capsule())

                        Spacer()

                        Button {
                            showDatePickerSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day()))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(UIColor.secondarySystemBackground), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // 1. Floating Capsule Station Selector
                    stationSelectorHero

                    // 2. Quick Station Switcher Chips
                    quickStationPillStrip

                    // 3. Line Filter Badges
                    lineFilterBar

                    // 4. Departures Content
                    if viewModel.isLoading && viewModel.trips.isEmpty {
                        loadingCardSection
                    } else if let error = viewModel.error, viewModel.trips.isEmpty {
                        errorStateView(error)
                    } else if filteredTrips.isEmpty {
                        emptyTripsStateView
                    } else {
                        // Hero Spotlight Next Train
                        if let nextTrip = nextUpcomingTrip {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("NEXT DEPARTURE")
                                        .font(.system(size: 11, weight: .black, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .tracking(1)
                                    Spacer()
                                    LivePulseIndicator()
                                }
                                .padding(.horizontal, 16)

                                NextTripHeroCard(trip: nextTrip, fromStation: viewModel.fromStation, toStation: viewModel.toStation)
                                    .padding(.horizontal, 16)
                            }
                        }

                        // Remaining Departures Stream
                        VStack(alignment: .leading, spacing: 10) {
                            Text("UPCOMING TRAINS (\(filteredTrips.count))")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundColor(.secondary)
                                .tracking(1)
                                .padding(.horizontal, 16)
                                .padding(.top, 8)

                            LazyVStack(spacing: 12) {
                                ForEach(filteredTrips) { trip in
                                    ModernTripCard(
                                        trip: trip,
                                        isExpanded: expandedTripId == trip.id,
                                        onToggleExpand: {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                                expandedTripId = (expandedTripId == trip.id) ? nil : trip.id
                                            }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.bottom, 32)
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Live Rail")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.loadTrips()
            }
            .sheet(isPresented: $viewModel.showFromPicker) {
                StationPickerSheet(
                    title: "Select Origin",
                    currentCode: viewModel.fromStation.stopCode,
                    location: location,
                    excludeCode: viewModel.toStation.stopCode,
                    lineScopeCode: selectedLineFilter,
                    onSelect: viewModel.selectFrom
                )
            }
            .sheet(isPresented: $viewModel.showToPicker) {
                StationPickerSheet(
                    title: "Select Destination",
                    currentCode: viewModel.toStation.stopCode,
                    location: location,
                    excludeCode: viewModel.fromStation.stopCode,
                    lineScopeCode: selectedLineFilter,
                    onSelect: viewModel.selectTo
                )
            }
            .sheet(isPresented: $showDatePickerSheet) {
                ServiceDatePickerSheet(
                    selectedDate: viewModel.selectedServiceDate,
                    onSelect: { date in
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

    // MARK: - Station Selector Hero
    private var stationSelectorHero: some View {
        VStack(spacing: 0) {
            // Origin Row
            Button {
                viewModel.showFromPicker = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color("GOGreen").opacity(0.15))
                            .frame(width: 38, height: 38)
                        Text(viewModel.fromStation.stopCode)
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("ORIGIN")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))
                            .tracking(0.8)

                        Text(viewModel.fromStation.displayName)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if let dist = location.userLocation.flatMap({ viewModel.fromStation.distanceString(from: $0) }) {
                        Text(dist)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(UIColor.tertiarySystemBackground), in: Capsule())
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Divider with animated swap button
            HStack {
                Rectangle()
                    .fill(Color(UIColor.separator).opacity(0.4))
                    .frame(height: 1)

                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                        viewModel.swapStations()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12, weight: .black))
                        Text("SWAP")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                    }
                    .foregroundColor(Color("GOGreen"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(UIColor.secondarySystemBackground), in: Capsule())
                    .overlay(Capsule().stroke(Color("GOGreen").opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(Color(UIColor.separator).opacity(0.4))
                    .frame(height: 1)
            }
            .padding(.horizontal, 14)

            // Destination Row
            Button {
                viewModel.showToPicker = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.purple.opacity(0.15))
                            .frame(width: 38, height: 38)
                        Text(viewModel.toStation.stopCode)
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundColor(.purple)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("DESTINATION")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(.purple)
                            .tracking(0.8)

                        Text(viewModel.toStation.displayName)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.04), radius: 10, y: 3)
        .padding(.horizontal, 16)
    }

    // MARK: - Quick Station Switcher Strip
    private var quickStationPillStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("QUICK DESTINATIONS")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.secondary)
                Spacer()
                Text("Tap to set destination")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickStations) { station in
                        let isSelected = (station.stopCode == viewModel.toStation.stopCode)
                        let isOrigin = (station.stopCode == viewModel.fromStation.stopCode)

                        Button {
                            guard !isOrigin else { return }
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                viewModel.selectTo(station)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(station.stopCode)
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .foregroundColor(isSelected ? .white : Color("GOGreen"))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(isSelected ? Color.white.opacity(0.2) : Color("GOGreen").opacity(0.12), in: RoundedRectangle(cornerRadius: 4))

                                Text(station.displayName)
                                    .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                                    .foregroundColor(isSelected ? .white : (isOrigin ? .secondary : .primary))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? Color("GOGreen") : Color(UIColor.secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected ? Color.clear : Color.primary.opacity(0.08),
                                    lineWidth: 1
                                )
                            )
                            .opacity(isOrigin ? 0.45 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .disabled(isOrigin)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Line Filter Bar
    private var lineFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    withAnimation { selectedLineFilter = nil }
                } label: {
                    Text("All Lines")
                        .font(.system(size: 12, weight: selectedLineFilter == nil ? .bold : .medium, design: .rounded))
                        .foregroundColor(selectedLineFilter == nil ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(selectedLineFilter == nil ? Color.primary : Color(UIColor.secondarySystemGroupedBackground), in: Capsule())
                }
                .buttonStyle(.plain)

                ForEach(GOLine.all, id: \.code) { line in
                    let isSelected = (selectedLineFilter == line.code)
                    let lineColor = line.displayColor

                    Button {
                        withAnimation {
                            selectedLineFilter = isSelected ? nil : line.code
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(lineColor)
                                .frame(width: 8, height: 8)

                            Text(line.shortName)
                                .font(.system(size: 12, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundColor(isSelected ? .white : .primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            isSelected ? lineColor : Color(UIColor.secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }

    // MARK: - Loading State
    private var loadingCardSection: some View {
        VStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .frame(height: 100)
                    .overlay(
                        HStack {
                            ProgressView()
                                .tint(Color("GOGreen"))
                            Text("Loading real-time train schedule...")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                        }
                    )
                    .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Empty States
    private var emptyTripsStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tram.fill.tunnel")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
                .padding(.top, 30)

            Text("No Scheduled Trains Found")
                .font(.system(size: 16, weight: .bold, design: .rounded))

            Text("Try swapping origin and destination, or selecting a different service date.")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func errorStateView(_ err: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 38))
                .foregroundColor(.orange)
                .padding(.top, 24)

            Text("Couldn't Load Trains")
                .font(.system(size: 16, weight: .bold, design: .rounded))

            Text(err)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button {
                Task { await viewModel.loadTrips() }
            } label: {
                Text("Retry")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Color("GOGreen"), in: Capsule())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

// MARK: - Next Trip Hero Card
private struct NextTripHeroCard: View {
    let trip: GoViewModel.GoTrip
    let fromStation: GOStation
    let toStation: GOStation

    private var lineColor: Color {
        (GOLine.find(code: trip.lineCode)?.displayColor ?? Color(hex: "#00853F"))
    }

    private var countdownMinutes: Int {
        // Ceil so 0–59s remaining is still 1 minute, not a misleading 0.
        let seconds = trip.departDate.timeIntervalSince(Date())
        guard seconds > 0 else { return 0 }
        return max(1, Int(ceil(seconds / 60)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top Row: Line & Realtime Pill
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(lineColor)
                        .frame(width: 10, height: 10)
                    Text(trip.lineName ?? "GO Train")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(lineColor.opacity(0.12), in: Capsule())

                if trip.isExpress {
                    Text("EXPRESS")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                }

                Spacer()

                // Status Badge
                HStack(spacing: 5) {
                    Circle()
                        .fill(trip.status == .delayed ? Color.red : Color("GOGreen"))
                        .frame(width: 7, height: 7)
                    Text(trip.status == .delayed ? (trip.statusDetail ?? "Delayed") : "On Time")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(trip.status == .delayed ? .red : Color("GOGreen"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    (trip.status == .delayed ? Color.red : Color("GOGreen")).opacity(0.10),
                    in: Capsule()
                )
            }

            // Big Countdown + Departure Time
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(countdownMinutes == 0 ? "BOARDING NOW" : "DEPARTS IN \(countdownMinutes) MIN")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundColor(countdownMinutes <= 5 ? Color.orange : Color.primary)

                    HStack(spacing: 8) {
                        Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.secondary)
                        Text(trip.arrivalDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                        Text("(\(trip.duration))")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                }

                Spacer()

                // Platform Badge
                VStack(alignment: .trailing, spacing: 2) {
                    if let plat = trip.platform, !plat.isEmpty {
                        Text("PLATFORM")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(.secondary)
                        Text(plat)
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundColor(Color("GOGreen"))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Color("GOGreen").opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    } else if let likely = trip.likelyPlatform {
                        Text("PREDICTED")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                        Text("PL \(likely)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color(UIColor.secondarySystemGroupedBackground), Color("GOGreen").opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color("GOGreen").opacity(0.25), lineWidth: 1.5)
        )
        .shadow(color: Color("GOGreen").opacity(0.08), radius: 14, y: 4)
    }
}

// MARK: - Modern Trip Card
private struct ModernTripCard: View {
    let trip: GoViewModel.GoTrip
    let isExpanded: Bool
    let onToggleExpand: () -> Void

    private var lineColor: Color {
        (GOLine.find(code: trip.lineCode)?.displayColor ?? Color(hex: "#00853F"))
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(alignment: .center, spacing: 14) {
                    // Left: Departure & Arrival Time Column
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)

                        HStack(spacing: 4) {
                            Text(trip.duration)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(.secondary)
                            Text("•")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                            Text("Arr \(trip.arrivalDate.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(minWidth: 105, alignment: .leading)

                    // Middle: Line code & destination info
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(trip.lineCode ?? "GO")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(lineColor, in: RoundedRectangle(cornerRadius: 5))

                            if trip.isExpress {
                                Text("EXP")
                                    .font(.system(size: 9, weight: .black, design: .monospaced))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                            }
                        }

                        if let stops = trip.timelineStops, !stops.isEmpty {
                            Text("\(stops.count) stops")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(.secondary)
                        }
                    }

                    Spacer()

                    // Right: Platform & Status
                    VStack(alignment: .trailing, spacing: 4) {
                        if let plat = trip.platform, !plat.isEmpty {
                            Text("PL \(plat)")
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .foregroundColor(Color("GOGreen"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color("GOGreen").opacity(0.12), in: Capsule())
                        } else if let pred = trip.likelyPlatform {
                            Text("PL ~\(pred)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.12), in: Capsule())
                        }

                        Text(trip.status == .delayed ? (trip.statusDetail ?? "Delayed") : "On Time")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(trip.status == .delayed ? .red : Color("GOGreen"))
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.secondary.opacity(0.6))
                        .padding(.leading, 2)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Expanded Timeline Stops Accordion
            if isExpanded, let timelineStops = trip.timelineStops, !timelineStops.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                        .padding(.horizontal, 14)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("ROUTE STOPS & TIMINGS")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.top, 10)

                        ForEach(Array(timelineStops.enumerated()), id: \.element.id) { index, stop in
                            HStack(spacing: 12) {
                                // Transit Line Node
                                VStack(spacing: 0) {
                                    Circle()
                                        .fill(stop.isPassed ? Color.secondary.opacity(0.4) : lineColor)
                                        .frame(width: 8, height: 8)
                                    if index < timelineStops.count - 1 {
                                        Rectangle()
                                            .fill(lineColor.opacity(0.3))
                                            .frame(width: 2, height: 20)
                                    }
                                }
                                .frame(width: 14)

                                Text(stop.name)
                                    .font(.system(size: 13, weight: stop.isMajor ? .bold : .medium, design: .rounded))
                                    .foregroundColor(stop.isPassed ? .secondary : .primary)

                                Spacer()

                                Text(stop.time.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(14)
                }
                .background(Color(UIColor.tertiarySystemGroupedBackground).opacity(0.5))
            }
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
    }
}

// MARK: - Live Pulse Indicator
private struct LivePulseIndicator: View {
    @State private var isPulsing = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
                .scaleEffect(isPulsing ? 1.25 : 0.85)
                .opacity(isPulsing ? 1.0 : 0.5)
                .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: isPulsing)

            Text("LIVE")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .foregroundColor(.green)
        }
        .onAppear { isPulsing = true }
    }
}
