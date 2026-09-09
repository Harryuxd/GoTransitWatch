import SwiftUI
import CoreLocation
import Combine

// MARK: - UI Option 3: Metro Line Schematic & Corridor Tracker ("Metro Flow")
struct MetroSchematicDeparturesView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location = LocationManager()

    @State private var selectedLineCode: String = "LW"
    @State private var selectedStationAction: GOStation? = nil
    @State private var showStationActionSheet: Bool = false
    @State private var showDatePickerSheet: Bool = false

    private var activeLine: GOLine {
        GOLine.find(code: selectedLineCode) ?? GOLine.all[0]
    }

    private var lineColor: Color {
        Color(hex: activeLine.color)
    }

    private var lineStations: [GOStation] {
        GOStation.stations(forLine: selectedLineCode)
    }

    private var upcomingTripsForRoute: [GoViewModel.GoTrip] {
        viewModel.trips.filter { $0.lineCode == selectedLineCode }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1. Line Selector Bar
                    lineSelectorBar

                    // 2. Interactive Route Schematic Map
                    routeSchematicContainer

                    // 3. Current Selected Route Banner
                    routeSummaryHeader

                    // 4. Live Departures on this Line
                    departuresSection
                }
                .padding(.bottom, 32)
            }
            .refreshable {
                await viewModel.loadTrips()
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Metro Flow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showDatePickerSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 13))
                            Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(lineColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(lineColor.opacity(0.12), in: Capsule())
                    }
                }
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
            .confirmationDialog(
                selectedStationAction?.displayName ?? "Station",
                isPresented: $showStationActionSheet,
                titleVisibility: .visible
            ) {
                if let station = selectedStationAction {
                    Button("Set as Origin (FROM)") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            viewModel.selectFrom(station)
                        }
                    }
                    Button("Set as Destination (TO)") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            viewModel.selectTo(station)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
            .task {
                if viewModel.trips.isEmpty {
                    await viewModel.loadTrips()
                }
            }
            .onChange(of: selectedLineCode) { _, newLine in
                // Set default from/to if not on current line
                let stations = GOStation.stations(forLine: newLine)
                if let first = stations.first, let last = stations.last, first != last {
                    viewModel.selectFrom(first)
                    viewModel.selectTo(last)
                }
            }
        }
    }

    // MARK: - Line Selector Bar
    private var lineSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GOLine.all, id: \.code) { line in
                    let isSelected = (selectedLineCode == line.code)
                    let clr = Color(hex: line.color)

                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                            selectedLineCode = line.code
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(line.shortName)
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundColor(isSelected ? .white : clr)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(isSelected ? Color.white.opacity(0.2) : clr.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))

                            Text(line.name)
                                .font(.system(size: 13, weight: isSelected ? .bold : .semibold, design: .rounded))
                                .foregroundColor(isSelected ? .white : .primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? clr : Color(UIColor.secondarySystemGroupedBackground),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                isSelected ? Color.clear : Color.primary.opacity(0.06),
                                lineWidth: 1
                            )
                        )
                        .shadow(color: isSelected ? clr.opacity(0.3) : Color.clear, radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    // MARK: - Route Schematic Container
    private var routeSchematicContainer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("INTERACTIVE CORRIDOR SCHEMATIC")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundColor(.secondary)
                    .tracking(0.8)

                Spacer()

                Text("Tap station to set route")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(lineColor)
            }
            .padding(.horizontal, 16)

            // Horizontal Schematic Railway Track
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(lineStations.enumerated()), id: \.element.stopCode) { index, station in
                        let isFrom = station.stopCode == viewModel.fromStation.stopCode
                        let isTo = station.stopCode == viewModel.toStation.stopCode
                        let isTerminal = index == 0 || index == lineStations.count - 1

                        Button {
                            selectedStationAction = station
                            showStationActionSheet = true
                        } label: {
                            VStack(spacing: 8) {
                                // Station Tag
                                if isFrom {
                                    Text("ORIGIN")
                                        .font(.system(size: 9, weight: .black, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color("GOGreen"), in: Capsule())
                                } else if isTo {
                                    Text("DEST")
                                        .font(.system(size: 9, weight: .black, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.purple, in: Capsule())
                                } else {
                                    Text(" ")
                                        .font(.system(size: 9, weight: .black, design: .monospaced))
                                        .padding(.vertical, 2)
                                }

                                // Railway Track Line & Station Node
                                ZStack {
                                    // Connecting Track Line
                                    HStack(spacing: 0) {
                                        Rectangle()
                                            .fill(index == 0 ? Color.clear : lineColor)
                                            .frame(height: 4)

                                        Rectangle()
                                            .fill(index == lineStations.count - 1 ? Color.clear : lineColor)
                                            .frame(height: 4)
                                    }
                                    .frame(width: 86)

                                    // Station Node Circle
                                    if isFrom {
                                        Circle()
                                            .fill(Color("GOGreen"))
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                                            .shadow(color: Color("GOGreen").opacity(0.6), radius: 6)
                                    } else if isTo {
                                        Circle()
                                            .fill(Color.purple)
                                            .frame(width: 22, height: 22)
                                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                                            .shadow(color: Color.purple.opacity(0.6), radius: 6)
                                    } else {
                                        Circle()
                                            .fill(isTerminal ? lineColor : Color(UIColor.systemBackground))
                                            .frame(width: isTerminal ? 16 : 12, height: isTerminal ? 16 : 12)
                                            .overlay(Circle().stroke(lineColor, lineWidth: 3))
                                    }
                                }

                                // Station Name & Code
                                VStack(spacing: 2) {
                                    Text(station.stopCode)
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .foregroundColor(isFrom ? Color("GOGreen") : (isTo ? .purple : .secondary))

                                    Text(station.displayName)
                                        .font(.system(size: 11, weight: (isFrom || isTo) ? .bold : .medium, design: .rounded))
                                        .foregroundColor((isFrom || isTo) ? .primary : .secondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(width: 78)
                                }
                            }
                            .frame(width: 86)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Route Summary Header
    private var routeSummaryHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SELECTED JOURNEY")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .foregroundColor(.secondary)

                HStack(spacing: 6) {
                    Text(viewModel.fromStation.displayName)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(Color("GOGreen"))

                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)

                    Text(viewModel.toStation.displayName)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(.purple)
                }
            }

            Spacer()

            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    viewModel.swapStations()
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(lineColor)
                    .padding(8)
                    .background(lineColor.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    // MARK: - Departures Section
    private var departuresSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CORRIDOR DEPARTURES")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .foregroundColor(.secondary)
                    .tracking(0.8)

                Spacer()

                if viewModel.isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                }
            }
            .padding(.horizontal, 16)

            if upcomingTripsForRoute.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.questionmark")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                        .padding(.top, 16)

                    Text("No trains currently found for this corridor.")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(upcomingTripsForRoute) { trip in
                        MetroTripCard(trip: trip, lineColor: lineColor)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Metro Trip Card
private struct MetroTripCard: View {
    let trip: GoViewModel.GoTrip
    let lineColor: Color

    private var countdownMinutes: Int {
        // Ceil so sub-minute remaining is 1, not a truncated 0.
        let seconds = trip.departDate.timeIntervalSince(Date())
        guard seconds > 0 else { return 0 }
        return max(1, Int(ceil(seconds / 60)))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center) {
                // Time & Countdown
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundColor(.primary)

                        Text("IN \(countdownMinutes) MIN")
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(countdownMinutes <= 10 ? .orange : Color("GOGreen"))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                (countdownMinutes <= 10 ? Color.orange : Color("GOGreen")).opacity(0.12),
                                in: Capsule()
                            )
                    }

                    Text("Estimated arrival \(trip.arrivalDate.formatted(date: .omitted, time: .shortened)) (\(trip.duration))")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                // Platform Badge
                if let plat = trip.platform, !plat.isEmpty {
                    VStack(spacing: 2) {
                        Text("PLATFORM")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundColor(.secondary)
                        Text(plat)
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .foregroundColor(lineColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(lineColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                } else if let pred = trip.likelyPlatform {
                    VStack(spacing: 2) {
                        Text("PREDICTED")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                        Text("PL \(pred)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            // Bottom Info Bar: Stops & Status
            HStack {
                if let stops = trip.timelineStops, !stops.isEmpty {
                    Label("\(stops.count) Stops on Route", systemImage: "point.filled.topleft.down.curvedto.point.bottomright.up")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                } else {
                    Label("Direct Service", systemImage: "bolt.horizontal.fill")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }

                Spacer()

                Text(trip.status == .delayed ? (trip.statusDetail ?? "Delayed") : "On Time")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(trip.status == .delayed ? .red : Color("GOGreen"))
            }
            .padding(.top, 4)
        }
        .padding(14)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 6, y: 2)
    }
}
