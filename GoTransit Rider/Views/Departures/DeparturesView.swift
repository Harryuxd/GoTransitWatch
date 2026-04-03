import SwiftUI
import CoreLocation

// MARK: - Go View
struct GoView: View {
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location  = LocationManager()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                // ── Route Header (FROM → TO with chevrons) ─────────────────
                GoRouteHeader(viewModel: viewModel, location: location)

                // ── Liquid Glass Search ────────────────────────────────────
                LiquidGlassSearchBar(text: $viewModel.searchText)

                // ── Content ────────────────────────────────────────────────
                if viewModel.sameStation {
                    SameStationPrompt()
                } else if viewModel.isLoading && viewModel.trips.isEmpty {
                    TrainLoadingView()
                } else if viewModel.filteredTrips.isEmpty {
                    EmptyTripsView(searchActive: !viewModel.searchText.isEmpty) {
                        viewModel.searchText = ""
                    }
                } else {
                    GoTripList(
                        trips:   viewModel.filteredTrips,
                        from:    viewModel.fromStation,
                        to:      viewModel.toStation,
                        updated: viewModel.lastUpdated
                    )
                }
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            // ── Nav bar ───────────────────────────────────────────────────
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.right.circle.fill")
                            .foregroundColor(Color("GOGreen"))
                            .font(.system(size: 14))
                        Text("GO")
                            .font(.system(size: 18, weight: .black))
                            .foregroundColor(Color("GOGreen"))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        PulseDot()
                        Button {
                            Task { await viewModel.loadTrips() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(Color("GOGreen"))
                        }
                    }
                }
            }
            // ── FROM station picker sheet ──────────────────────────────────
            .sheet(isPresented: $viewModel.showFromPicker) {
                StationPickerSheet(
                    title:          "From",
                    currentCode:    viewModel.fromStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.toStation.stopCode,
                    onSelect:       viewModel.selectFrom
                )
            }
            // ── TO station picker sheet ────────────────────────────────────
            .sheet(isPresented: $viewModel.showToPicker) {
                StationPickerSheet(
                    title:          "To",
                    currentCode:    viewModel.toStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.fromStation.stopCode,
                    onSelect:       viewModel.selectTo
                )
            }
        }
        .task {
            location.requestLocationIfNeeded()
            await viewModel.loadTrips()
            viewModel.startAutoRefresh()
        }
        .onChange(of: location.nearestStation) { _, nearest in
            if let nearest { viewModel.applyNearestStation(nearest) }
        }
        .onDisappear { viewModel.stopAutoRefresh() }
    }
}

// MARK: - Route Header
struct GoRouteHeader: View {
    @ObservedObject var viewModel: GoViewModel
    @ObservedObject var location:  LocationManager

    var isNearestFrom: Bool {
        location.nearestStation?.stopCode == viewModel.fromStation.stopCode
    }

    var distanceText: String? {
        location.userLocation.flatMap {
            viewModel.fromStation.distanceString(from: $0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // ── FROM row (big title style with chevron) ─────────────────
            Button {
                viewModel.showFromPicker = true
            } label: {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FROM")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(Color("GOGreen"))

                        HStack(alignment: .center, spacing: 10) {
                            Text(viewModel.fromStation.displayName)
                                .font(.system(size: 30, weight: .black))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            Image(systemName: "chevron.down")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(Color("GOGreen"))
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // ── Distance info (not tappable) ────────────────────────────
            HStack(spacing: 6) {
                if isNearestFrom {
                    Label(
                        distanceText.map { "\($0) away · Nearest to you" } ?? "Nearest to you",
                        systemImage: "location.fill"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color("GOGreen"))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            // ── Connector ────────────────────────────────────────────────
            HStack(spacing: 14) {
                // Dashed vertical line
                VStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        Circle()
                            .fill(Color(UIColor.systemGray3))
                            .frame(width: 3, height: 3)
                    }
                }
                .frame(width: 20)
                .padding(.leading, 26)

                Divider()
            }
            .frame(height: 24)

            // ── TO row ──────────────────────────────────────────────────
            Button {
                viewModel.showToPicker = true
            } label: {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TO")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)

                        HStack(alignment: .center, spacing: 10) {
                            Text(viewModel.toStation.displayName)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            Image(systemName: "chevron.down")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()

                    // Swap button
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                            viewModel.hasManualFrom = true
                            let tmp             = viewModel.fromStation
                            viewModel.fromStation = viewModel.toStation
                            viewModel.toStation   = tmp
                            Task { await viewModel.loadTrips() }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(Color("GOGreen"))
                            .symbolEffect(.bounce, value: viewModel.fromStation.stopCode)
                    }
                    .padding(.trailing, 20)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
        }
        .background(Color(UIColor.systemBackground))
    }
}

// MARK: - Trip List
struct GoTripList: View {
    let trips:   [GoViewModel.GoTrip]
    let from:    GOStation
    let to:      GOStation
    let updated: Date?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                // Summary row
                if let updated {
                    HStack {
                        Text("TODAY'S SERVICE")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Updated \(updated.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }

                ForEach(trips) { trip in
                    GoTripCard(trip: trip, from: from, to: to)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color(UIColor.systemGroupedBackground))
    }
}

// MARK: - Trip Card
struct GoTripCard: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to:   GOStation

    var lineColor: Color {
        Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left accent bar
            Rectangle()
                .fill(lineColor)
                .frame(width: 4)
                .opacity(trip.status == .cancelled ? 0.3 : 1)

            VStack(alignment: .leading, spacing: 12) {

                // ── Times row ──────────────────────────────────────────
                HStack(alignment: .center) {
                    // Depart
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trip.departTime)
                            .font(.system(size: 26, weight: .black, design: .monospaced))
                            .foregroundColor(.primary)
                        Text(from.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    // Journey line visual
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(lineColor.opacity(0.3))
                            .frame(height: 1.5)
                        Image(systemName: "train.side.front.car")
                            .font(.system(size: 12))
                            .foregroundColor(lineColor)
                            .padding(.horizontal, 5)
                            .background(Color(UIColor.systemBackground))
                        Rectangle()
                            .fill(lineColor.opacity(0.3))
                            .frame(height: 1.5)
                    }
                    .frame(maxWidth: .infinity)

                    // Arrive
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(trip.arrivalTime)
                            .font(.system(size: 26, weight: .black, design: .monospaced))
                            .foregroundColor(.primary)
                        Text(to.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                // ── Meta row ───────────────────────────────────────────
                HStack(spacing: 10) {
                    // Line badge
                    if let code = trip.lineCode {
                        Text(code)
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(lineColor)
                            .cornerRadius(5)
                    }

                    // Duration
                    Label(trip.duration, systemImage: "clock")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)

                    Spacer()

                    // Platform
                    if let plt = trip.platform {
                        VStack(spacing: 1) {
                            Text("PLT")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary)
                            Text(plt)
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundColor(lineColor)
                        }
                    }

                    // Status badge
                    StatusBadge(status: trip.status)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(
                trip.status == .boarding
                    ? Color("GOGreen").opacity(0.04)
                    : Color(UIColor.systemBackground)
            )
        }
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Same Station Prompt
struct SameStationPrompt: View {
    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "arrow.up.arrow.down.circle")
                .font(.system(size: 56))
                .foregroundColor(Color("GOGreen").opacity(0.5))
            Text("Choose your route")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(.primary)
            Text("Tap the FROM or TO station above\nto set your route")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
    }
}

// MARK: - Empty Trips View
struct EmptyTripsView: View {
    var searchActive: Bool = false
    var onClear: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: searchActive ? "magnifyingglass" : "train.side.rear.car")
                .font(.system(size: 52))
                .foregroundColor(.secondary)
            Text(searchActive ? "No results" : "No service found")
                .font(.headline)
            Text(searchActive
                 ? "Try a different line or trip number"
                 : "No upcoming trips for this route.\nCheck back soon or try a different time.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if searchActive, let onClear {
                Button("Clear Search", action: onClear)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color("GOGreen"))
            }
            Spacer()
        }
    }
}

// MARK: - Pulse Dot
struct PulseDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color("GOGreen").opacity(0.3))
                .frame(width: pulse ? 14 : 8, height: pulse ? 14 : 8)
                .animation(.easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulse)
            Circle()
                .fill(Color("GOGreen"))
                .frame(width: 8, height: 8)
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Status Badge (shared with TripDetailView)
struct StatusBadge: View {
    let status: DepartureStatus

    var body: some View {
        Text(status.label.uppercased())
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundColor(status.color)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(status.color.opacity(0.12))
            .cornerRadius(5)
    }
}

// MARK: - Train Loading View (shared)
struct TrainLoadingView: View {
    @State private var offset: CGFloat = -80

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "train.side.front.car")
                .font(.system(size: 52))
                .foregroundColor(Color("GOGreen"))
                .offset(x: offset)
                .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: offset)
            Text("Loading service…")
                .foregroundColor(.secondary)
            Spacer()
        }
        .onAppear { offset = 80 }
    }
}

// MARK: - Liquid Glass Search Bar (shared)
struct LiquidGlassSearchBar: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFocused ? Color("GOGreen") : Color.secondary)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)

            TextField("", text: $text, prompt:
                Text("Search lines, trip\u{00A0}#, destination\u{2026}")
                    .foregroundStyle(Color.secondary.opacity(0.7))
            )
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)

            if !text.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { text = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.secondary)
                        .font(.system(size: 17))
                }
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassEffect(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    isFocused ? Color("GOGreen").opacity(0.55) : Color.clear,
                    lineWidth: 1.5
                )
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        )
        .scaleEffect(isFocused ? 1.015 : 1)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: isFocused)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }
}

// MARK: - Station Picker Sheet (shared, used for both FROM and TO)
struct StationPickerSheet: View {
    let title:       String
    let currentCode: String             // currently selected stop code (shows checkmark)
    @ObservedObject var location: LocationManager
    var excludeCode: String? = nil      // optionally exclude one station (the other end)
    let onSelect:    (GOStation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var lineFilter: String? = nil
    @State private var searchText: String  = ""

    var stations: [GOStation] {
        var list = lineFilter == nil
            ? GOStation.all
            : GOStation.all.filter { $0.lines.contains(lineFilter!) }

        if !searchText.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.stopCode.localizedCaseInsensitiveContains(searchText)
            }
        }

        if let userLoc = location.userLocation {
            return list.sorted { $0.distance(from: userLoc) < $1.distance(from: userLoc) }
        }
        return list.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        StationLinePill(code: "All", label: "All Stations",
                                        color: Color("GOGreen"), isSelected: lineFilter == nil) {
                            lineFilter = nil
                        }
                        ForEach(GOLine.all, id: \.code) { line in
                            StationLinePill(
                                code: line.code, label: line.name,
                                color: Color(hex: line.color),
                                isSelected: lineFilter == line.code
                            ) {
                                lineFilter = (lineFilter == line.code) ? nil : line.code
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .background(Color(UIColor.systemBackground))
                .overlay(alignment: .bottom) { Divider() }

                List(stations) { station in
                    StationPickerRow(
                        station:    station,
                        isSelected: station.stopCode == currentCode,
                        isNearest:  station.stopCode == location.nearestStation?.stopCode,
                        distance:   station.distanceString(from: location.userLocation)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelect(station)
                        dismiss()
                    }
                    .listRowBackground(Color(UIColor.systemBackground))
                    .listRowSeparatorTint(Color(UIColor.systemGray5))
                }
                .listStyle(.plain)
                .searchable(text: $searchText, prompt: "Search stations…")
            }
            .navigationTitle(title + " Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundColor(Color("GOGreen"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
    }
}

// MARK: - Station Line Pill
struct StationLinePill: View {
    let code: String; let label: String; let color: Color
    let isSelected: Bool; let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if code != "All" {
                    Text(code)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                }
                Text(code == "All" ? label : String(label.split(separator: " ").first ?? Substring(label)))
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(isSelected ? .white : color)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(isSelected ? color : color.opacity(0.12))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Station Picker Row
struct StationPickerRow: View {
    let station: GOStation; let isSelected: Bool
    let isNearest: Bool; let distance: String?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isSelected ? Color("GOGreen") : Color("GOGreen").opacity(0.10))
                    .frame(width: 40, height: 40)
                Image(systemName: isSelected ? "checkmark" : "tram.fill")
                    .font(.system(size: isSelected ? 14 : 16))
                    .foregroundColor(isSelected ? .white : Color("GOGreen"))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(station.displayName)
                        .font(.system(size: 15, weight: isSelected ? .bold : .semibold))
                        .foregroundColor(.primary)
                    if isNearest {
                        Label("Nearest", systemImage: "location.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color("GOGreen"))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color("GOGreen").opacity(0.10))
                            .clipShape(Capsule())
                    }
                }
                HStack(spacing: 4) {
                    ForEach(station.lines, id: \.self) { code in
                        if let line = GOLine.find(code: code) {
                            Text(code)
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color(hex: line.color))
                                .cornerRadius(3)
                        }
                    }
                }
            }

            Spacer()

            if let dist = distance {
                Text(dist)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}
