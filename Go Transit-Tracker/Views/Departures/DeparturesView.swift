import SwiftUI
import CoreLocation
import Combine

// MARK: - Go View
struct GoView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel = GoViewModel()
    @StateObject private var location  = LocationManager()
    @State private var showFavoritesSheet = false
    @State private var showRemindersSheet = false
    @State private var showDatePickerSheet = false

    private var currentRouteKey: String {
        "\(viewModel.fromStation.stopCode)|\(viewModel.toStation.stopCode)"
    }

    private var isCurrentRouteFavorite: Bool {
        settings.favoriteRouteKeys.contains(currentRouteKey)
    }

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isPadLayout {
                    ipadScheduleWorkspace
                } else {
                    phoneScheduleLayout
                }
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(isPadLayout ? "Schedule" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isPadLayout {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showDatePickerSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.abbreviated).day().year()))
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .allowsTightening(true)
                                    .layoutPriority(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color("GOGreen"))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        HStack(spacing: 12) {
                            Button {
                                openReminders()
                            } label: {
                                Image(systemName: "bell.badge")
                                    .foregroundColor(Color("GOGreen"))
                            }

                            Button {
                                openFavorites()
                            } label: {
                                Image(systemName: "heart.text.square")
                                    .foregroundColor(Color("GOGreen"))
                            }

                            Button(action: toggleCurrentRouteFavorite) {
                                Image(systemName: isCurrentRouteFavorite ? "heart.fill" : "heart")
                                    .foregroundColor(isCurrentRouteFavorite ? .pink : Color("GOGreen"))
                            }
                        }
                    }
                }
            }
            .popover(isPresented: activeBinding($viewModel.showFromPicker, when: isPadLayout)) {
                StationPickerSheet(
                    title:          "From",
                    currentCode:    viewModel.fromStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.toStation.stopCode,
                    onSelect:       viewModel.selectFrom
                )
                .frame(minWidth: 360, idealWidth: 420, minHeight: 520)
            }
            .sheet(isPresented: activeBinding($viewModel.showFromPicker, when: !isPadLayout)) {
                StationPickerSheet(
                    title:          "From",
                    currentCode:    viewModel.fromStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.toStation.stopCode,
                    onSelect:       viewModel.selectFrom
                )
            }
            .popover(isPresented: activeBinding($viewModel.showToPicker, when: isPadLayout)) {
                StationPickerSheet(
                    title:          "To",
                    currentCode:    viewModel.toStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.fromStation.stopCode,
                    onSelect:       viewModel.selectTo
                )
                .frame(minWidth: 360, idealWidth: 420, minHeight: 520)
            }
            .sheet(isPresented: activeBinding($viewModel.showToPicker, when: !isPadLayout)) {
                StationPickerSheet(
                    title:          "To",
                    currentCode:    viewModel.toStation.stopCode,
                    location:       location,
                    excludeCode:    viewModel.fromStation.stopCode,
                    onSelect:       viewModel.selectTo
                )
            }
            .sheet(isPresented: $showFavoritesSheet) {
                FavoriteRoutesSheet(
                    favoriteRouteKeys: $settings.favoriteRouteKeys,
                    recentRouteKeys: $settings.recentRouteKeys,
                    selectedRouteKey: currentRouteKey
                ) { fromCode, toCode in
                    let selectedKey = "\(fromCode)|\(toCode)"
                    guard let fromStation = GOStation.station(forStopCode: fromCode),
                          let toStation = GOStation.station(forStopCode: toCode) else { return }
                    viewModel.selectFrom(fromStation)
                    viewModel.selectTo(toStation)
                    settings.recordRecentRouteKey(selectedKey)
                    prioritizeFavoriteRouteKey(selectedKey)
                }
                .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showRemindersSheet) {
                NavigationStack {
                    SavedRemindersView(reminderManager: ReminderManager.shared)
                }
                .presentationDetents(isPadLayout ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showDatePickerSheet) {
                ServiceDatePickerSheet(selectedDate: viewModel.selectedServiceDate) { date in
                    viewModel.setSelectedServiceDate(date)
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $entitlementManager.presentedPaywallSource) { source in
                ProPaywallView(source: source)
                    .presentationDetents(isPadLayout ? [.large] : [.fraction(0.95)])
                    .presentationDragIndicator(.visible)
            }
        }
        .task {
            if settings.allowAutoSwitchFromStation || settings.preferNearbyStations {
                location.requestLocationIfNeeded()
            }
            await viewModel.loadTrips()
            await entitlementManager.refreshEntitlements()
            settings.recordRecentRouteKey(currentRouteKey)
            viewModel.startPlatformBootstrap()
            if settings.autoRefreshDepartures {
                viewModel.startAutoRefresh()
            }
            entitlementManager.presentHomeUpsellIfNeeded()
        }
        .onChange(of: location.nearestStation) { _, nearest in
            guard settings.allowAutoSwitchFromStation, let nearest else { return }
            viewModel.applyNearestStation(nearest, force: true)
        }
        .onChange(of: settings.allowAutoSwitchFromStation) { _, isEnabled in
            if isEnabled {
                location.requestLocationIfNeeded()
            }
            guard isEnabled, let nearest = location.nearestStation else { return }
            viewModel.applyNearestStation(nearest, force: true)
        }
        .onChange(of: settings.preferNearbyStations) { _, isEnabled in
            if isEnabled {
                location.requestLocationIfNeeded()
            }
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
        .onChange(of: currentRouteKey) { _, newKey in
            settings.recordRecentRouteKey(newKey)
            guard settings.favoriteRouteKeys.contains(newKey) else { return }
            prioritizeFavoriteRouteKey(newKey)
        }
        .onDisappear {
            viewModel.stopAutoRefresh()
            viewModel.stopPlatformBootstrap()
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.widgetRouteRequestedNotification)) { notification in
            guard let userInfo = notification.userInfo,
                  let fromCode = userInfo["fromCode"] as? String,
                  let toCode = userInfo["toCode"] as? String else { return }
            viewModel.applyExternalRoute(fromCode: fromCode, toCode: toCode)
        }
        .onReceive(NotificationCenter.default.publisher(for: SharedDefaults.paywallRequestedNotification)) { notification in
            let raw = notification.userInfo?["source"] as? String
            let source = PurchaseSource(rawValue: raw ?? "") ?? .lockedWidget
            entitlementManager.presentPaywall(source: source)
        }
    }

    private func toggleCurrentRouteFavorite() {
        openFavorites()
    }

    private func prioritizeFavoriteRouteKey(_ routeKey: String) {
        guard let idx = settings.favoriteRouteKeys.firstIndex(of: routeKey) else { return }
        if idx == 0 { return }
        settings.favoriteRouteKeys.remove(at: idx)
        settings.favoriteRouteKeys.insert(routeKey, at: 0)
    }

    private func openFavorites() {
        if entitlementManager.hasAccess(to: .favorites) {
            showFavoritesSheet = true
        } else {
            entitlementManager.presentPaywall(source: .favorites, bypassSessionLimit: true)
        }
    }

    private func openReminders() {
        if entitlementManager.hasAccess(to: .reminders) {
            showRemindersSheet = true
        } else {
            entitlementManager.presentPaywall(source: .reminders, bypassSessionLimit: true)
        }
    }

    private var phoneScheduleLayout: some View {
        VStack(spacing: 0) {
            GoRouteHeader(
                viewModel: viewModel,
                location: location
            )

            ProPromoBanner()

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

            tripResultsContent
        }
    }

    private var ipadScheduleWorkspace: some View {
        GeometryReader { proxy in
            let compactWorkspace = proxy.size.width < 1180
            let horizontalPadding = compactWorkspace ? 18.0 : 24.0

            VStack(alignment: .leading, spacing: compactWorkspace ? 18 : IPadPolish.panelSpacing) {
                scheduleControlSection
                scheduleResultsSection(compactWorkspace: compactWorkspace)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, 24)
        }
    }

    private var scheduleControlSection: some View {
        schedulePrimaryPanel {
            VStack(alignment: .leading, spacing: 18) {
                railEyebrow("Route control")
                GoRouteHeader(
                    viewModel: viewModel,
                    location: location
                )

                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        railEyebrow("Service date")
                        Button {
                            showDatePickerSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Color("GOGreen"))
                                    .frame(width: 32, height: 32)
                                    .background(Color("GOGreen").opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(viewModel.selectedServiceDate.formatted(.dateTime.weekday(.wide)))
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundStyle(.primary)
                                    Text(viewModel.selectedServiceDate.formatted(.dateTime.month(.wide).day().year()))
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 0)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(Color("GOGreen").opacity(0.035))
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !viewModel.sameStation {
                        VStack(alignment: .leading, spacing: 10) {
                            railEyebrow("Filters")
                            Text("Service filters")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                            Toggle("Show buses for this route", isOn: $viewModel.includeBuses)
                                .tint(Color("GOGreen"))
                            Text("Adjust your route view without hiding departures.")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                VStack(alignment: .leading, spacing: IPadPolish.sectionSpacing) {
                    railEyebrow("Trip tools")
                    Text("Quick actions")
                        .font(.system(size: 19, weight: .bold, design: .rounded))

                    HStack(alignment: .top, spacing: 12) {
                        actionButton(
                            title: entitlementManager.hasAccess(to: .reminders) ? "Saved reminders" : "Unlock reminders",
                            subtitle: entitlementManager.hasAccess(to: .reminders) ? "Review and manage your trip reminders." : "Open GO Rider Pro to use reminder features.",
                            systemImage: "bell.badge"
                        ) {
                            openReminders()
                        }

                        actionButton(
                            title: entitlementManager.hasAccess(to: .favorites) ? "Favorite routes" : "Unlock favorites",
                            subtitle: entitlementManager.hasAccess(to: .favorites) ? "Jump between recent and favorite routes faster." : "Open GO Rider Pro to save favorite routes.",
                            systemImage: "heart.text.square"
                        ) {
                            openFavorites()
                        }
                    }
                }
            }
        }
    }

    private func scheduleResultsSection(compactWorkspace: Bool) -> some View {
        scheduleResultsPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        railEyebrow("Current route")
                        Text("\(viewModel.fromStation.stopCode) → \(viewModel.toStation.stopCode)")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundStyle(Color("GOGreen"))
                        Text("\(viewModel.fromStation.displayName) to \(viewModel.toStation.displayName)")
                            .font(.system(size: compactWorkspace ? 22 : 24, weight: .bold, design: .rounded))
                            .lineLimit(2)
                        Text("Live departures, platforms, and trip timeline details update in place.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }

                tripResultsContent
            }
        }
    }

    @ViewBuilder
    private var tripResultsContent: some View {
        if viewModel.sameStation {
            SameStationPrompt()
        } else if viewModel.isLoading && viewModel.trips.isEmpty {
            TrainLoadingView()
        } else if let error = viewModel.error, viewModel.trips.isEmpty {
            ServiceErrorView(message: error)
        } else if viewModel.filteredTrips.isEmpty {
            if let nextAvailableTrip = viewModel.nextAvailableTrip {
                GoTripList(
                    trips: [nextAvailableTrip],
                    from: viewModel.fromStation,
                    to: viewModel.toStation,
                    updated: viewModel.lastUpdated,
                    routeFare: viewModel.routeFare,
                    serviceDate: viewModel.selectedServiceDate
                )
            } else {
                EmptyTripsView(
                    nextAvailableTrip: viewModel.nextAvailableTrip,
                    destination: viewModel.toStation,
                    timeFormat: settings.timeFormat
                )
            }
        } else {
            GoTripList(
                trips: viewModel.filteredTrips,
                from: viewModel.fromStation,
                to: viewModel.toStation,
                updated: viewModel.lastUpdated,
                routeFare: viewModel.routeFare,
                serviceDate: viewModel.selectedServiceDate
            )
        }
    }

    private func schedulePrimaryPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IPadPolish.cardPadding)
        .background(Color(UIColor.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.cardCornerRadius, style: .continuous))
        .shadow(color: IPadPolish.shadowColor, radius: IPadPolish.shadowRadius, y: IPadPolish.shadowYOffset)
    }

    private func scheduleSecondaryPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IPadPolish.cardPadding)
        .background(Color.white.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous)
                .stroke(Color.black.opacity(0.03), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.03), radius: 10, y: 4)
    }

    private func scheduleResultsPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(Color(UIColor.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: IPadPolish.cardCornerRadius, style: .continuous))
        .shadow(color: IPadPolish.shadowColor, radius: IPadPolish.shadowRadius, y: IPadPolish.shadowYOffset)
    }

    private func actionButton(title: String, subtitle: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color("GOGreen"))
                    .frame(width: 28, height: 28)
                    .background(Color("GOGreen").opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Color("GOGreen").opacity(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.plain)
    }

    private func railEyebrow(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .foregroundStyle(Color("GOGreen").opacity(0.9))
            .tracking(0.8)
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
            HStack(spacing: 0) {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                        viewModel.swapStations()
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .foregroundColor(Color("GOGreen"))
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(
                            Circle()
                                .fill(.ultraThinMaterial)
                        )
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.55), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.12), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(.leading, 20)
            .frame(height: 44)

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

struct ServiceDatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate: Date
    let onSelect: (Date) -> Void

    init(selectedDate: Date, onSelect: @escaping (Date) -> Void) {
        _selectedDate = State(initialValue: selectedDate)
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker(
                    "Service Date",
                    selection: $selectedDate,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Color("GOGreen"))
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .navigationTitle("Choose Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        onSelect(Calendar.current.startOfDay(for: selectedDate))
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .buttonStyle(.borderedProminent)
                    .tint(Color("GOGreen"))
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

// MARK: - Trip List
struct GoTripList: View {
    @EnvironmentObject private var settings: AppSettings
    let trips:   [GoViewModel.GoTrip]
    let from:    GOStation
    let to:      GOStation
    let updated: Date?
    let routeFare: FareQuote?
    let serviceDate: Date
    @State private var now = Date()
    @State private var lastAutoScrolledTripID: String?

    private var nextUpcomingTripID: String? {
        trips.first(where: { $0.status != .departed && $0.departDate > now })?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if let updated {
                    HStack {
                        Text(serviceDateHeader)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Updated \(relativeUpdatedText(from: updated, now: now))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                ForEach(trips) { trip in
                    GoTripCard(trip: trip, from: from, to: to, routeFare: routeFare, allowsExpansion: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 5)
                        .id(trip.id)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(UIColor.systemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.black.opacity(0.04), lineWidth: 1)
            }
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { value in
                now = value
                guard let targetID = nextUpcomingTripID, targetID != lastAutoScrolledTripID else { return }
                lastAutoScrolledTripID = targetID
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(targetID, anchor: .top)
                }
            }
            .onChange(of: trips.map(\.id).joined(separator: "|")) { _, _ in
                guard let targetID = nextUpcomingTripID, targetID != lastAutoScrolledTripID else { return }
                lastAutoScrolledTripID = targetID
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(targetID, anchor: .top)
                }
            }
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

    private var serviceDateHeader: String {
        if Calendar.current.isDateInToday(serviceDate) {
            return "TODAY'S SERVICE"
        }
        return serviceDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
            .uppercased()
    }
}

// MARK: - Trip Card
// MARK: - Trip Card
struct GoTripCard: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to:   GOStation
    let routeFare: FareQuote?
    let allowsExpansion: Bool

    @State private var isExpanded = false
    @State private var customReminderMinutes = 20
    @State private var isShowingCustomReminderSheet = false
    @State private var isShowingReminderActionSheet = false
    @State private var reminderToast: ReminderToast?
    @State private var now = Date()
    @StateObject private var timelineLoader = GoTripTimelineLoader()

    var lineColor: Color {
        Color(hex: GOLine.find(code: trip.lineCode)?.color ?? "#00853F")
    }

    private var isDeparted: Bool {
        trip.status == .departed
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
        if trip.status == .departed {
            return "Departed"
        }
        if hasConfirmedPlatform, let platform = trip.platform {
            return "Platform \(platform)"
        }
        if hasLikelyPlatform, let platform = trip.likelyPlatform {
            return "Predicted platform: \(platform)"
        }
        return "Platform --"
    }

    private var platformBadgeColor: Color {
        if trip.status == .departed {
            return Color(hex: "#DDDDDD")
        }
        if hasConfirmedPlatform {
            return lineColor
        }
        if hasLikelyPlatform {
            return Color(hex: "#DDDDDD")
        }
        return lineColor.opacity(0.7)
    }

    private var platformBadgeTextColor: Color {
        if trip.status == .departed {
            return .black
        }
        if hasLikelyPlatform && !hasConfirmedPlatform {
            return .black
        }
        return .white
    }

    private var platformStatusText: String? {
        nil
    }

    private var expressBadgeText: String? {
        trip.isExpress ? "Express" : nil
    }

    private var bottomNoteText: String? {
        trip.isLastTrainToday ? "Last train today" : nil
    }

    private var reminderPayload: TripReminderPayload {
        TripReminderPayload(
            id: trip.id,
            routeLabel: "\(compactStationName(from)) → \(compactStationName(to))",
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fromName: from.displayName,
            toName: to.displayName,
            departureDate: trip.departDate,
            lineName: trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? "GO Service",
            lineCode: trip.lineCode,
            tripNumber: trip.tripNumber,
            platformText: reminderPlatformText,
            statusLabel: trip.status.label,
            statusDetail: trip.statusDetail,
            mode: trip.mode == .bus ? "bus" : "train"
        )
    }

    private var reminderPlatformText: String? {
        if hasConfirmedPlatform, let platform = trip.platform {
            return "Platform \(platform)"
        }
        if hasLikelyPlatform, let platform = trip.likelyPlatform {
            return "Predicted platform \(platform)"
        }
        return nil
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
            return ""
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

    private var cardBackgroundColor: Color {
        if isDeparted {
            return Color(UIColor.secondarySystemBackground)
        }
        if trip.status == .boarding {
            return Color("GOGreen").opacity(0.04)
        }
        return Color(UIColor.systemBackground)
    }

    private var shouldShowStatusBadge: Bool {
        trip.status != .onTime &&
        trip.status != .scheduled &&
        trip.status != .departed &&
        trip.status != .delayed
    }

    private var timelineStops: [GoViewModel.TimelineStop] {
        if !timelineLoader.stops.isEmpty {
            return timelineLoader.stops
        }
        return trip.timelineStops ?? []
    }

    private var lastPassedTimelineIndex: Int? {
        timelineStops.lastIndex(where: { $0.time <= now })
    }

    private var approachingTimelineIndex: Int? {
        guard let lastPassedTimelineIndex else { return timelineStops.isEmpty ? nil : 0 }
        let nextIndex = lastPassedTimelineIndex + 1
        return nextIndex < timelineStops.count ? nextIndex : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Left accent bar
                Rectangle()
                    .fill(lineColor)
                    .frame(width: 4)
                    .opacity(trip.status == .cancelled ? 0.3 : (isDeparted ? 0.45 : 1))

                VStack(alignment: .leading, spacing: 12) {

                    // ── Times row ──────────────────────────────────────────
                    HStack(alignment: .center) {
                        // Depart
                        VStack(alignment: .leading, spacing: 2) {
                            Text(trip.departDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 19, weight: .black, design: .monospaced))
                                .foregroundColor(isDeparted ? .secondary : .primary)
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
                            if let expressBadgeText {
                                Text(expressBadgeText)
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(lineColor)
                                    .clipShape(Capsule())
                            }
                            if let bottomNoteText {
                                PulsingBadgeText(text: bottomNoteText)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        // Arrive
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(trip.arrivalDate.formattedTransitTime(using: settings.timeFormat))
                                .font(.system(size: 19, weight: .black, design: .monospaced))
                                .foregroundColor(isDeparted ? .secondary : .primary)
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
                cardBackgroundColor
            )
            .opacity(isDeparted ? 0.62 : 1)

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
                                passed:   stop.time <= now,
                                isApproaching: idx == approachingTimelineIndex && stop.time > now,
                                topSegmentActive: idx > 0 && isTimelineSegmentActive(leadingIndex: idx - 1),
                                bottomSegmentActive: idx < timelineStops.count - 1 && isTimelineSegmentActive(leadingIndex: idx),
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
        .shadow(color: Color.black.opacity(isDeparted ? 0.02 : 0.05), radius: isDeparted ? 3 : 6, x: 0, y: 2)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if let reminderToast {
                ReminderToastView(toast: reminderToast)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .contextMenu {
            Button {
                Task {
                    await addToCalendar()
                }
            } label: {
                Label("Add to Calendar", systemImage: "calendar.badge.plus")
            }

            Divider()

            ForEach(ReminderLeadTime.allCases, id: \.id) { leadTime in
                Button {
                    Task {
                        await scheduleReminder(leadTime)
                    }
                } label: {
                    Label("Remind me in \(leadTime.label)", systemImage: "bell.badge")
                }
            }

            Button {
                customReminderMinutes = 20
                isShowingCustomReminderSheet = true
            } label: {
                Label("Custom time", systemImage: "clock.badge")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                isShowingReminderActionSheet = true
            } label: {
                Label("Remind me", systemImage: "bell.badge")
            }
            .tint(Color("GOGreen"))
        }
        .onTapGesture {
            guard allowsExpansion else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86, blendDuration: 0.18)) {
                isExpanded.toggle()
            }
        }
        .sheet(isPresented: $isShowingCustomReminderSheet) {
            CustomReminderSheet(minutesBeforeDeparture: $customReminderMinutes) {
                Task {
                    if await scheduleReminder(.custom(customReminderMinutes)) {
                        isShowingCustomReminderSheet = false
                    }
                }
            }
            .presentationDetents([.height(250)])
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Remind me", isPresented: $isShowingReminderActionSheet, titleVisibility: .visible) {
            Button("5 mins before departure") {
                Task {
                    await scheduleReminder(.fiveMinutes)
                }
            }

            Button("15 mins before departure") {
                Task {
                    await scheduleReminder(.fifteenMinutes)
                }
            }

            Button("30 mins before departure") {
                Task {
                    await scheduleReminder(.thirtyMinutes)
                }
            }

            Button("Cancel", role: .cancel) { }
        }
        .task(id: isExpanded) {
            guard allowsExpansion else { return }
            guard isExpanded else { return }
            await timelineLoader.loadIfNeeded(for: trip, from: from, to: to)
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    private func compactStationName(_ station: GOStation) -> String {
        station.name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    private func scheduleReminder(_ leadTime: ReminderLeadTime) async -> Bool {
        do {
            let message = try await ReminderManager.shared.scheduleReminder(for: reminderPayload, leadTime: leadTime)
            showToast(message, style: .success)
            return true
        } catch {
            if let reminderError = error as? ReminderError, reminderError == .premiumRequired {
                entitlementManager.presentPaywall(source: .reminders)
            }
            showToast(error.localizedDescription, style: .error)
            return false
        }
    }

    @MainActor
    private func addToCalendar() async {
        do {
            let message = try await CalendarManager.shared.addDepartureEvent(for: reminderPayload)
            showToast(message, style: .success)
        } catch {
            showToast(error.localizedDescription, style: .error)
        }
    }

    @MainActor
    private func showToast(_ message: String, style: ReminderToast.Style) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.88)) {
            reminderToast = ReminderToast(message: message, style: style)
        }

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard reminderToast?.message == message else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                reminderToast = nil
            }
        }
    }

    private func isTimelineSegmentActive(leadingIndex: Int) -> Bool {
        guard let lastPassedTimelineIndex else { return false }
        return leadingIndex <= lastPassedTimelineIndex
    }
}

struct ReminderToastView: View {
    let toast: ReminderToast

    private var backgroundColor: Color {
        switch toast.style {
        case .success:
            return Color("GOGreen")
        case .error:
            return Color.black.opacity(0.85)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 12, weight: .bold))
            Text(toast.message)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(2)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(backgroundColor)
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.12), radius: 6, x: 0, y: 2)
    }
}

private struct PulsingBadgeText: View {
    let text: String
    @State private var isPulsing = false

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .foregroundStyle(Color("GOGreen"))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color("GOGreen").opacity(0.12))
            .clipShape(Capsule())
            .scaleEffect(isPulsing ? 1.04 : 0.98)
            .opacity(isPulsing ? 1 : 0.72)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
    }
}

struct CustomReminderSheet: View {
    @Binding var minutesBeforeDeparture: Int
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose how many minutes before departure you want to be reminded.")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(minutesBeforeDeparture) minutes before")
                            .font(.system(size: 22, weight: .black))
                        Text("You can use this to time when to leave for the station.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                    }

                    Stepper("Adjust reminder time", value: $minutesBeforeDeparture, in: 1...180, step: 5)
                        .tint(Color("GOGreen"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .padding(16)
                .background(Color(UIColor.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Custom Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("GOGreen"))
                    .foregroundStyle(.white)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set Reminder") {
                        onConfirm()
                    }
                    .fontWeight(.bold)
                    .buttonStyle(.borderedProminent)
                    .tint(Color("GOGreen"))
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

// MARK: - Favorite Routes Sheet
struct FavoriteRoutesSheet: View {
    @Binding var favoriteRouteKeys: [String]
    @Binding var recentRouteKeys: [String]
    let selectedRouteKey: String
    var isReadOnly = false
    let onSelectRoute: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss

    private func parseRoutes(from keys: [String]) -> [(key: String, from: GOStation, to: GOStation)] {
        keys.compactMap { key in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2,
                  let from = GOStation.station(forStopCode: parts[0]),
                  let to = GOStation.station(forStopCode: parts[1]) else { return nil }
            return (key: key, from: from, to: to)
        }
    }

    private var favoriteRoutes: [(key: String, from: GOStation, to: GOStation)] {
        parseRoutes(from: favoriteRouteKeys)
    }

    private var recentRoutes: [(key: String, from: GOStation, to: GOStation)] {
        parseRoutes(from: recentRouteKeys.filter { !favoriteRouteKeys.contains($0) })
    }

    var body: some View {
        NavigationStack {
            List {
                if favoriteRoutes.isEmpty && recentRoutes.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("No saved routes yet")
                            .font(.headline)
                        Text("Browse a route and it will appear here. Favorite any route to pin it at the top.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                }

                if !favoriteRoutes.isEmpty {
                    Section("Favorite Routes") {
                        ForEach(favoriteRoutes, id: \.key) { route in
                            RouteSheetRow(
                                route: route,
                                selectedRouteKey: selectedRouteKey,
                                isFavorite: true
                            ) {
                                onSelectRoute(route.from.stopCode, route.to.stopCode)
                                dismiss()
                            }
                            .swipeActions(edge: .trailing) {
                                if !isReadOnly {
                                    Button(role: .destructive) {
                                        favoriteRouteKeys.removeAll { $0 == route.key }
                                    } label: {
                                        Label("Unfavorite", systemImage: "heart.slash")
                                    }
                                }
                            }
                        }
                    }
                }

                if !recentRoutes.isEmpty {
                    Section("Recently Viewed") {
                        ForEach(recentRoutes, id: \.key) { route in
                            RouteSheetRow(
                                route: route,
                                selectedRouteKey: selectedRouteKey,
                                isFavorite: false
                            ) {
                                onSelectRoute(route.from.stopCode, route.to.stopCode)
                                dismiss()
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isReadOnly {
                                    Button {
                                        favoriteRouteKeys.removeAll { $0 == route.key }
                                        favoriteRouteKeys.insert(route.key, at: 0)
                                    } label: {
                                        Label("Favorite", systemImage: "heart")
                                    }
                                    .tint(.pink)

                                    Button(role: .destructive) {
                                        recentRouteKeys.removeAll { $0 == route.key }
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Routes")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct RouteSheetRow: View {
    let route: (key: String, from: GOStation, to: GOStation)
    let selectedRouteKey: String
    let isFavorite: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Image(systemName: isFavorite ? "heart.fill" : "clock.arrow.circlepath")
                    .foregroundColor(isFavorite ? .pink : Color("GOGreen"))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(route.from.displayName) → \(route.to.displayName)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("Stops: \(route.from.stopCode) to \(route.to.stopCode)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if route.key == selectedRouteKey {
                    Text("Current")
                        .font(.caption2)
                        .foregroundColor(Color("GOGreen"))
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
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
    var nextAvailableTrip: GoViewModel.GoTrip? = nil
    var destination: GOStation? = nil
    var timeFormat: AppSettings.TimeFormat = .twelveHour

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
                 : emptyMessage)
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

    private var emptyMessage: String {
        guard let nextAvailableTrip, let destination else {
            return "No upcoming trips for this route.\nCheck back soon or try a different time."
        }

        let departTime = nextAvailableTrip.departDate.formattedTransitTime(using: timeFormat)
        return "No departures right now.\nNext train to \(destination.displayName) is at \(departTime)."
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
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    isFocused ? Color("GOGreen").opacity(0.55) : Color.clear,
                    lineWidth: 1.5
                )
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        )
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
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

    private var selectedLinePillID: String {
        lineFilter ?? "ALL"
    }

    private var preferredLineCode: String? {
        guard let currentStation = GOStation.station(forStopCode: currentCode) else { return nil }

        if let excludeCode,
           let otherStation = GOStation.station(forStopCode: excludeCode) {
            let currentLines = Set(currentStation.lines)
            let otherLines = Set(otherStation.lines)
            let shared = currentLines.intersection(otherLines)
            if let sharedPreferred = GOLine.all.first(where: { shared.contains($0.code) })?.code {
                return sharedPreferred
            }
        }

        return GOLine.all.first(where: { currentStation.lines.contains($0.code) })?.code
    }

    var stations: [GOStation] {
        var list = lineFilter.map { selectedLine in
            GOStation.all.filter { $0.lines.contains(selectedLine) }
        } ?? GOStation.all

        if !searchText.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(searchText) ||
                $0.stopCode.localizedCaseInsensitiveContains(searchText)
            }
        }

        // Always keep Union Station pinned to the top.
        if settings.preferNearbyStations, let userLoc = location.userLocation {
            return list.sorted { lhs, rhs in
                if lhs.stopCode == "UN" { return true }
                if rhs.stopCode == "UN" { return false }
                return lhs.distance(from: userLoc) < rhs.distance(from: userLoc)
            }
        }
        return list.sorted { lhs, rhs in
            if lhs.stopCode == "UN" { return true }
            if rhs.stopCode == "UN" { return false }
            return lhs.name < rhs.name
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filter pills
                ScrollViewReader { pillsProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            StationLinePill(code: "All", label: "All Stations",
                                            color: Color("GOGreen"), isSelected: lineFilter == nil) {
                                lineFilter = nil
                            }
                            .id("ALL")
                            ForEach(GOLine.all, id: \.code) { line in
                                StationLinePill(
                                    code: line.code, label: line.name,
                                    color: Color(hex: line.color),
                                    isSelected: lineFilter == line.code
                                ) {
                                    lineFilter = (lineFilter == line.code) ? nil : line.code
                                }
                                .id(line.code)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .onAppear {
                        scrollLinePillsToSelected(using: pillsProxy)
                    }
                    .onChange(of: lineFilter) { _, _ in
                        scrollLinePillsToSelected(using: pillsProxy)
                    }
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
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .onAppear {
            lineFilter = preferredLineCode
        }
        .onChange(of: currentCode) { _, _ in
            lineFilter = preferredLineCode
        }
        .onChange(of: excludeCode) { _, _ in
            lineFilter = preferredLineCode
        }
    }

    private func scrollLinePillsToSelected(using proxy: ScrollViewProxy) {
        let target = selectedLinePillID
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(target, anchor: .center)
            }
        }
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
