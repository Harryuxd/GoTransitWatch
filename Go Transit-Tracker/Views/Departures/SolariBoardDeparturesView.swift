import SwiftUI
import CoreLocation
import Combine

// MARK: - UI Option 2: Solari Departure Board ("Live Board")
struct SolariBoardDeparturesView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location = LocationManager()

    @State private var selectedCorridor: String? = "LW"
    @State private var onlyTrains: Bool = true
    @State private var expandedRowId: String? = nil
    @State private var showDatePicker: Bool = false
    @State private var autoRefreshTimer: Timer?

    // Common GO rail lines
    private let corridors = GOLine.all

    private var displayTrips: [GoViewModel.GoTrip] {
        var list = viewModel.trips
        if let selectedCorridor {
            list = list.filter { $0.lineCode == selectedCorridor }
        }
        if onlyTrains {
            list = list.filter { $0.mode == .train }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Digital Board Dark Background
                Color(hex: "#0E1117")
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        // Header Board Banner
                        boardHeaderBanner

                        // Corridor Selector Tabs
                        corridorSelectorBar

                        // Station Route Selector
                        stationRouteMatrix

                        // Board Column Legend
                        boardColumnLegend

                        // The Board Rows
                        if viewModel.isLoading && viewModel.trips.isEmpty {
                            boardLoadingRows
                        } else if displayTrips.isEmpty {
                            boardEmptyState
                        } else {
                            VStack(spacing: 6) {
                                ForEach(displayTrips) { trip in
                                    SolariBoardRow(
                                        trip: trip,
                                        isExpanded: expandedRowId == trip.id,
                                        onTap: {
                                            withAnimation(.easeInOut(duration: 0.25)) {
                                                expandedRowId = (expandedRowId == trip.id) ? nil : trip.id
                                            }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                    }
                    .padding(.bottom, 32)
                }
                .refreshable {
                    await viewModel.loadTrips()
                }
            }
            .navigationTitle("Live Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(hex: "#0E1117"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showDatePicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 12))
                            Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                        }
                        .foregroundColor(.amberLED)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .sheet(isPresented: $viewModel.showFromPicker) {
                StationPickerSheet(
                    title: "Board Origin",
                    currentCode: viewModel.fromStation.stopCode,
                    location: location,
                    excludeCode: viewModel.toStation.stopCode,
                    lineScopeCode: selectedCorridor,
                    onSelect: viewModel.selectFrom
                )
            }
            .sheet(isPresented: $viewModel.showToPicker) {
                StationPickerSheet(
                    title: "Board Destination",
                    currentCode: viewModel.toStation.stopCode,
                    location: location,
                    excludeCode: viewModel.fromStation.stopCode,
                    lineScopeCode: selectedCorridor,
                    onSelect: viewModel.selectTo
                )
            }
            .sheet(isPresented: $showDatePicker) {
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

    // MARK: - Board Header Banner
    private var boardHeaderBanner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("GO TRANSIT")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundColor(.greenLED)

                    Text("• LIVE TERMINAL DISPLAY")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Text(Date().formatted(date: .omitted, time: .standard))
                    .font(.system(size: 18, weight: .black, design: .monospaced))
                    .foregroundColor(.amberLED)
            }

            Spacer()

            // Direction Quick Invert Toggle
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                    viewModel.swapStations()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.swap")
                        .font(.system(size: 11, weight: .black))
                    Text("REVERSE")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.amberLED, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    // MARK: - Corridor Selector Bar
    private var corridorSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    withAnimation { selectedCorridor = nil }
                } label: {
                    Text("ALL LINES")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundColor(selectedCorridor == nil ? .black : .white.opacity(0.8))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            selectedCorridor == nil ? Color.greenLED : Color(hex: "#1F2430"),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                }
                .buttonStyle(.plain)

                ForEach(corridors, id: \.code) { line in
                    let isSelected = (selectedCorridor == line.code)
                    let lineColor = line.displayColor

                    Button {
                        withAnimation {
                            selectedCorridor = isSelected ? nil : line.code
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(line.shortName)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                            Text(line.name.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .foregroundColor(isSelected ? .white : .white.opacity(0.7))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? lineColor : Color(hex: "#1F2430"),
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isSelected ? Color.white.opacity(0.4) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    // MARK: - Station Route Matrix
    private var stationRouteMatrix: some View {
        HStack(spacing: 8) {
            // Origin Box
            Button {
                viewModel.showFromPicker = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DEPARTING FROM")
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .foregroundColor(.greenLED)

                    Text(viewModel.fromStation.displayName.uppercased())
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(hex: "#171B24"), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.greenLED.opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .black))
                .foregroundColor(.secondary)

            // Destination Box
            Button {
                viewModel.showToPicker = true
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ARRIVING AT")
                        .font(.system(size: 8, weight: .black, design: .monospaced))
                        .foregroundColor(.amberLED)

                    Text(viewModel.toStation.displayName.uppercased())
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(hex: "#171B24"), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.amberLED.opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
    }

    // MARK: - Board Column Legend
    private var boardColumnLegend: some View {
        HStack(spacing: 8) {
            Text("TIME")
                .frame(width: 68, alignment: .leading)
            Text("LINE / SERVICE")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("TRACK")
                .frame(width: 52, alignment: .center)
            Text("STATUS")
                .frame(width: 76, alignment: .trailing)
        }
        .font(.system(size: 9, weight: .black, design: .monospaced))
        .foregroundColor(.secondary.opacity(0.8))
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    // MARK: - Loading Rows
    private var boardLoadingRows: some View {
        VStack(spacing: 6) {
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(hex: "#171B24"))
                    .frame(height: 52)
                    .overlay(
                        HStack {
                            Text("SYNCHRONIZING BOARD...")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.amberLED.opacity(0.8))
                        }
                    )
            }
        }
        .padding(.horizontal, 12)
    }

    // MARK: - Empty State
    private var boardEmptyState: some View {
        VStack(spacing: 12) {
            Text("NO SCHEDULED SERVICES ON BOARD")
                .font(.system(size: 13, weight: .black, design: .monospaced))
                .foregroundColor(.amberLED)
                .padding(.top, 24)

            Text("Please select another line corridor or change station origin / destination.")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

// MARK: - Solari Board Row
private struct SolariBoardRow: View {
    let trip: GoViewModel.GoTrip
    let isExpanded: Bool
    let onTap: () -> Void

    private var lineColor: Color {
        (GOLine.find(code: trip.lineCode)?.displayColor ?? Color(hex: "#00853F"))
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                HStack(spacing: 8) {
                    // Time Column (Digital LED font)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(trip.departDate.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 13, weight: .black, design: .monospaced))
                            .foregroundColor(.amberLED)

                        Text(trip.duration)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    .frame(width: 68, alignment: .leading)

                    // Line & Route
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(trip.lineCode ?? "GO")
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(lineColor, in: RoundedRectangle(cornerRadius: 3))

                            Text(trip.lineName ?? "GO Train")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        HStack(spacing: 6) {
                            if trip.isExpress {
                                Text("EXPRESS")
                                    .font(.system(size: 8, weight: .black, design: .monospaced))
                                    .foregroundColor(.orange)
                            }
                            if let num = trip.tripNumber {
                                Text("#\(num)")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Track / Platform (Amber Box)
                    ZStack {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.black.opacity(0.6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color.amberLED.opacity(0.4), lineWidth: 1)
                            )
                            .frame(width: 48, height: 28)

                        if let plat = trip.platform, !plat.isEmpty {
                            Text(plat)
                                .font(.system(size: 13, weight: .black, design: .monospaced))
                                .foregroundColor(.amberLED)
                        } else if let likely = trip.likelyPlatform {
                            Text("~\(likely)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.orange)
                        } else {
                            Text("--")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(width: 52, alignment: .center)

                    // Status Pill
                    statusPill
                        .frame(width: 76, alignment: .trailing)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(Color(hex: "#171B24"))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Expanded Stopping Pattern Matrix
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    Divider().background(Color.white.opacity(0.1))

                    Text("ROUTE STATIONS & SCHEDULED ETA")
                        .font(.system(size: 9, weight: .black, design: .monospaced))
                        .foregroundColor(.greenLED)

                    if let stops = trip.timelineStops, !stops.isEmpty {
                        ForEach(stops) { stop in
                            HStack {
                                Circle()
                                    .fill(stop.isPassed ? Color.secondary : Color.greenLED)
                                    .frame(width: 6, height: 6)

                                Text(stop.name.uppercased())
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(stop.isPassed ? .secondary : .white)

                                Spacer()

                                Text(stop.time.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(.amberLED)
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        Text("Direct or non-stop service between selected stations.")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(12)
                .background(Color(hex: "#11141B"))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    @ViewBuilder
    private var statusPill: some View {
        switch trip.status {
        case .onTime:
            Text("ON TIME")
                .font(.system(size: 9, weight: .black, design: .monospaced))
                .foregroundColor(.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.greenLED, in: RoundedRectangle(cornerRadius: 4))
        case .delayed:
            Text(trip.statusDetail?.uppercased() ?? "DELAY")
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .foregroundColor(.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.amberLED, in: RoundedRectangle(cornerRadius: 4))
        case .boarding:
            Text("BOARDING")
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .foregroundColor(.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.greenLED, in: RoundedRectangle(cornerRadius: 4))
        case .cancelled:
            Text("CANCELLED")
                .font(.system(size: 8, weight: .black, design: .monospaced))
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.red, in: RoundedRectangle(cornerRadius: 4))
        default:
            Text("SCHED")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundColor(.white.opacity(0.8))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
        }
    }
}

// MARK: - LED Color Extensions
private extension Color {
    static let amberLED = Color(hex: "#FFAE19")
    static let greenLED = Color(hex: "#00E676")
}
