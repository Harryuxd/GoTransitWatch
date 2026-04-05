import SwiftUI
import CoreLocation
import Combine

// MARK: - Go View
struct GoView: View {
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location  = LocationManager()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {

                // ── Route Header (FROM → TO with chevrons) ─────────────────
                GoRouteHeader(viewModel: viewModel, location: location)

                // ── Liquid Glass Search ────────────────────────────────────
                LiquidGlassSearchBar(text: $viewModel.searchText)

                if !viewModel.sameStation {
                    HStack {
                        Toggle("", isOn: $viewModel.includeBuses)
                            .labelsHidden()
                            .tint(Color("GOGreen"))
                        Label("Show Buses", systemImage: "bus.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                // ── Content ────────────────────────────────────────────────
                if viewModel.sameStation {
                    SameStationPrompt()
                } else if viewModel.isLoading && viewModel.trips.isEmpty {
                    TrainLoadingView()
                } else if let error = viewModel.error, viewModel.trips.isEmpty {
                    ServiceErrorView(message: error)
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
                    Button {
                        Task { await viewModel.loadTrips() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(Color("GOGreen"))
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
            viewModel.startPlatformBootstrap()
            if settings.autoRefreshDepartures {
                viewModel.startAutoRefresh()
            }
        }
        .onChange(of: location.nearestStation) { _, nearest in
            guard settings.allowAutoSwitchFromStation, let nearest else { return }
            viewModel.applyNearestStation(nearest, force: true)
        }
        .onChange(of: settings.allowAutoSwitchFromStation) { _, isEnabled in
            guard isEnabled, let nearest = location.nearestStation else { return }
            viewModel.applyNearestStation(nearest, force: true)
        }
        .onChange(of: settings.showBusesByDefault) { _, showBuses in
            viewModel.includeBuses = showBuses
        }
        .onChange(of: viewModel.includeBuses) { _, showBuses in
            settings.showBusesByDefault = showBuses
        }
        .onChange(of: settings.autoRefreshDepartures) { _, isEnabled in
            if isEnabled {
                viewModel.startAutoRefresh()
            } else {
                viewModel.stopAutoRefresh()
            }
        }
        .onDisappear {
            viewModel.stopAutoRefresh()
            viewModel.stopPlatformBootstrap()
        }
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
                            viewModel.swapStations()
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Color("GOGreen"))
                            .frame(width: 40, height: 40)
                            .glassEffect(in: Circle())
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
                            )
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
    @EnvironmentObject private var settings: AppSettings
    let trips:   [GoViewModel.GoTrip]
    let from:    GOStation
    let to:      GOStation
    let updated: Date?
    @State private var now = Date()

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
                        Text("Updated \(relativeUpdatedText(from: updated, now: now))")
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
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    private func relativeUpdatedText(from updated: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(updated)))
        if seconds < 60 { return "\(seconds)s ago" }

        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }

        let hours = minutes / 60
        let remMinutes = minutes % 60
        if remMinutes == 0 { return "\(hours)h ago" }
        return "\(hours)h \(remMinutes)m ago"
    }
}

// MARK: - Trip Card
// MARK: - Trip Card
struct GoTripCard: View {
    @EnvironmentObject private var settings: AppSettings
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to:   GOStation

    @State private var isExpanded = false
    @StateObject private var timelineLoader = GoTripTimelineLoader()

    var lineColor: Color {
        Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    private var hasConfirmedPlatform: Bool {
        if let platform = trip.platform {
            return !platform.isEmpty
        }
        return false
    }

    private var hasLikelyPlatform: Bool {
        if let platform = trip.likelyPlatform {
            return !platform.isEmpty
        }
        return false
    }

    private var platformText: String {
        if hasConfirmedPlatform, let platform = trip.platform {
            return "Platform \(platform)"
        }
        if hasLikelyPlatform, let platform = trip.likelyPlatform {
            return "Likely \(platform)"
        }
        return "Platform --"
    }

    private var platformBadgeColor: Color {
        if hasConfirmedPlatform {
            return lineColor
        }
        if hasLikelyPlatform {
            return Color(hex: "#DDDDDD")
        }
        return lineColor.opacity(0.7)
    }

    private var platformBadgeTextColor: Color {
        if hasLikelyPlatform && !hasConfirmedPlatform {
            return .black
        }
        return .white
    }

    private var platformStatusText: String? {
        guard hasLikelyPlatform,
              let confidence = trip.likelyPlatformConfidence,
              let samples = trip.likelyPlatformSampleSize else { return nil }
        let pct = Int((confidence * 100).rounded())
        return "Historical estimate \(pct)% (\(samples) samples)"
    }

    private var countdownText: String {
        let seconds = trip.departDate.timeIntervalSinceNow
        if seconds <= 0 { return "Now" }
        let totalMinutes = Int(ceil(seconds / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours == 0 {
            return totalMinutes == 1 ? "in 1min" : "in \(totalMinutes)mins"
        }

        if minutes == 0 {
            return hours == 1 ? "in 1hr" : "in \(hours)hrs"
        }

        let hourText = hours == 1 ? "1hr" : "\(hours)hrs"
        let minuteText = minutes == 1 ? "1min" : "\(minutes)mins"
        return "in \(hourText) \(minuteText)"
    }

    private var centerLabelText: String {
        switch trip.status {
        case .delayed:
            if let detail = trip.statusDetail, !detail.isEmpty {
                return "Delayed \(detail)"
            }
            return "Delayed"
        case .boarding:
            return "Boarding"
        case .departed:
            return "Departed"
        case .cancelled:
            return "Cancelled"
        case .onTime, .scheduled:
            return countdownText
        }
    }

    private var centerLabelColor: Color {
        switch trip.status {
        case .delayed, .boarding, .departed, .cancelled:
            return trip.status.color
        case .onTime, .scheduled:
            return .secondary
        }
    }

    private var shouldShowStatusBadge: Bool {
        trip.status != .onTime && trip.status != .scheduled
    }

    private var timelineStops: [GoViewModel.TimelineStop] {
        if !timelineLoader.stops.isEmpty {
            return timelineLoader.stops
        }
        return trip.timelineStops ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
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
                            Text(trip.departDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 19, weight: .black, design: .monospaced))
                                .foregroundColor(.primary)
                            Text(from.name.truncated(to: 14))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        // Journey line visual
                        VStack(spacing: 4) {
                            Text(platformText)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundColor(platformBadgeTextColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(platformBadgeColor)
                                .cornerRadius(5)

                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(lineColor.opacity(0.3))
                                    .frame(height: 1.5)
                                Image(systemName: trip.mode == .bus ? "bus.fill" : "train.side.front.car")
                                    .font(.system(size: 12))
                                    .foregroundColor(lineColor)
                                    .padding(.horizontal, 5)
                                Rectangle()
                                    .fill(lineColor.opacity(0.3))
                                    .frame(height: 1.5)
                            }

                            Text(centerLabelText)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(centerLabelColor)
                            if let platformStatusText {
                                Text(platformStatusText)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        // Arrive
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(trip.arrivalDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 19, weight: .black, design: .monospaced))
                                .foregroundColor(.primary)
                            Text(to.name.truncated(to: 14))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            if shouldShowStatusBadge {
                                StatusBadge(status: trip.status, detail: trip.statusDetail)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
            .background(
                trip.status == .boarding
                    ? Color("GOGreen").opacity(0.04)
                    : Color(UIColor.systemBackground)
            )

            // ── Expanded Timeline ───────────────────────────────────────
            if isExpanded {
                Divider()
                    .padding(.horizontal, 14)
                    .transition(.opacity)

                VStack(alignment: .leading, spacing: 0) {
                    Text("FULL SCHEDULE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.leading, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 8)

                    if timelineLoader.isLoading && timelineStops.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(Color("GOGreen"))
                            Text("Loading trip stops…")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    } else if let error = timelineLoader.error, timelineStops.isEmpty {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 16)
                    } else {
                        ForEach(Array(timelineStops.enumerated()), id: \.element.id) { idx, stop in
                            StopTimelineRow(
                                name:     stop.name,
                                time:     stop.time.formattedTransitTime(using: settings.timeFormat),
                                passed:   stop.time <= Date(),
                                lineColor: lineColor,
                                isFirst:  idx == 0,
                                isLast:   idx == timelineStops.count - 1
                            )
                        }
                        .padding(.bottom, 12)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.systemBackground))
                .transition(
                    .asymmetric(
                        insertion: .scale(scale: 0.97, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.985, anchor: .top).combined(with: .opacity)
                    )
                )
            }
        }
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86, blendDuration: 0.18)) {
                isExpanded.toggle()
            }
        }
        .task(id: isExpanded) {
            guard isExpanded else { return }
            await timelineLoader.loadIfNeeded(for: trip, from: from, to: to)
        }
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

// MARK: - Service Error View
struct ServiceErrorView: View {
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 52))
                .foregroundColor(.orange)
            Text("Live service unavailable")
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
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
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon)
                .font(.system(size: 8, weight: .bold))
            Text(status.label.uppercased())
                .font(.system(size: 8, weight: .bold, design: .monospaced))
            if let detail, !detail.isEmpty {
                Text("•")
                    .font(.system(size: 7, weight: .bold))
                Text(detail)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
            }
        }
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
    @EnvironmentObject private var settings: AppSettings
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

        if settings.preferNearbyStations, let userLoc = location.userLocation {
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
                        HStack(spacing: 3) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Nearest")
                                .font(.system(size: 10, weight: .bold))
                        }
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
