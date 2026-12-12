//
//  TransitV2RootView.swift
//  Go Transit-Tracker
//
//  Find My-style shell (iPhone):
//  • Root = persistent map only (no tab bar at this level).
//  • Root presents one always-on native `.sheet` whose content is
//    `ShellMainTabChrome` — a native `TabView` (My Trips, Union,
//    Settings + `Tab(role: .search)` Home). Map is hidden.
//  • Trip detail / Wrapped are native `.sheet`s presented from that chrome,
//    stacked above the tab bar (Image 11).
//
//  All presentation uses system sheet + tab APIs (`presentationDetents`,
//  `presentationBackgroundInteraction`, `Tab(role: .search)`, etc.).
//

import SwiftUI
import CoreLocation

/// Selection value for the native `TabView`: the sections, the Routes board
/// (`.search`), Buses, and the rightmost Find tab (`.find`).
enum ShellTab: Hashable {
    case section(AppSection)
    case search
    case buses
    /// Rightmost `role: .search` tab hosting the "Add Route" flow.
    case find
}

struct TransitV2RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    private var selection: AppSection {
        get { appShellNavigation.resolvedSelectedSection }
        nonmutating set { appShellNavigation.resolvedSelectedSection = newValue }
    }

    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var mapController = ShellMapController()
    @State private var isHomeSheetPresented = true
    @State private var selectedDetent: PresentationDetent = Self.mediumDetent
    /// MapKit is expensive on first init — paint the sheet chrome first.
    @State private var isMapReady = false
    /// Home chrome sheet is always presented (Find My pattern); never dismissed.
    // Tall enough to clear the pinned header + tab bar and reveal ~1 train row.
    private static let smallDetent: PresentationDetent = .height(250)
    private static let mediumDetent: PresentationDetent = .fraction(0.52)
    private static let detents: Set<PresentationDetent> = [smallDetent, mediumDetent, .large]

    /// Plan tabs: no peek detent; medium is the floor (and the default for Routes and Buses).
    private var homeSheetDetents: Set<PresentationDetent> {
        appShellNavigation.isPresentingExpandedPlanTab
            ? [Self.mediumDetent, .large]
            : Self.detents
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var isPadSidePanelVisible = true
    @State private var isDuoPartiallyOpen = false
    /// iPhone Duo's status column on the closed display; zero on other iPhones.
    @State private var statusColumnInset: CGFloat = 0
    /// iPhone Duo's closed display puts the map buttons in the system's vertical bar.
    @State private var usesVerticalMapBar = false

    private var isPadLayout: Bool {
        usesWideShellLayout(horizontalSizeClass)
    }

    var body: some View {
        Group {
            if isPadLayout {
                iPadRootLayout
            } else {
                iPhoneRootLayout
            }
        }
        .animation(.easeInOut(duration: 0.3), value: isDuoPartiallyOpen)
        .modifier(ShellHingeWidthObserver(isPartiallyOpen: $isDuoPartiallyOpen))
        .environment(\.shellUsesWideLayout, isPadLayout)
        .onChange(of: isPadLayout, initial: true) { _, isWide in
            appShellNavigation.updateSecondaryPaneLayout(isWide: isWide)
        }
        .onChange(of: selection) { _, newValue in
            applyDetent(for: newValue)
            applyMapContext(for: newValue)
        }
        .onChange(of: appShellNavigation.isPresentingSearchTab) { _, _ in
            applyPlanTabDetent()
            if !appShellNavigation.isPresentingExpandedPlanTab { applyMapContext(for: selection) }
        }
        .onChange(of: appShellNavigation.isPresentingBusesTab) { _, _ in
            applyPlanTabDetent()
            if !appShellNavigation.isPresentingExpandedPlanTab { applyMapContext(for: selection) }
        }
        .onChange(of: appShellNavigation.isPresentingFindTab) { _, _ in
            applyPlanTabDetent()
            if !appShellNavigation.isPresentingExpandedPlanTab { applyMapContext(for: selection) }
        }
        .onChange(of: appShellNavigation.prefersLargeHomeSheet) { _, wantsLarge in
            guard wantsLarge else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                selectedDetent = .large
            }
            appShellNavigation.prefersLargeHomeSheet = false
        }
        .onChange(of: appShellNavigation.prefersMediumHomeSheet) { _, wantsMedium in
            guard wantsMedium else { return }
            withAnimation(.easeInOut(duration: 0.3)) {
                selectedDetent = Self.mediumDetent
            }
            appShellNavigation.prefersMediumHomeSheet = false
        }
        .task {
            #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-UITesting"), let index = arguments.firstIndex(of: "-UITestStation"),
               index + 1 < arguments.count, let station = GOStation.station(forStopCode: arguments[index + 1]) {
                settings.stationPhotoLayoutEnabled = !arguments.contains("-UITestClassicStation")
                settings.appearance = arguments.contains("-UITestStationDark") ? .dark : .light
                try? await Task.sleep(for: .seconds(1))
                appShellNavigation.presentStationDetail(MapStationPoint(id: station.stopCode, stopCode: station.stopCode,
                    title: station.displayName, coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude), servedLines: station.lines))
            }
            #endif
        }
        .onAppear {
            if appShellNavigation.isPresentingExpandedPlanTab {
                selectedDetent = planTabDetent
            }
            applyDetent(for: selection)
            applyMapContext(for: selection)
        }
        .onReceive(NotificationCenter.default.publisher(for: GOAssistantIntentsBridge.openAlertsNotification)) { _ in
            selection = .settings
        }
        .onReceive(NotificationCenter.default.publisher(for: GOAssistantIntentsBridge.openTransitMapNotification)) { _ in
            if let map = TransitMapCatalog.all.first {
                appShellNavigation.presentTransitMap(map)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: GOAssistantIntentsBridge.openStationNotification)) { notification in
            if let stopCode = notification.userInfo?["stopCode"] as? String {
                appShellNavigation.openRoute(fromCode: stopCode, toCode: "UN", settings: settings)
            }
        }
        .onChange(of: focusSignature) { _, _ in
            // Union shows the whole network; don't override it with a trip path.
            guard selection != .union else { return }
            applyMapContext(for: selection)
        }
    }

    // MARK: - My Trips path on the persistent map

    /// The trip whose path the background map highlights: the actively tracked
    /// train, else the most recently saved My Trips entry.
    private var focusedPayload: TripReminderPayload? {
        tracker.activeTrackingPayload ?? tracker.savedTrips.first
    }

    private var focusSignature: String { focusedPayload?.id ?? "" }

    /// Drives the persistent map from the selected tab:
    /// • Union → show the whole GO network (every corridor radiates from Union)
    ///   with no single trip highlighted, and fit it in view.
    /// • Everything else → follow the rider's My Trips lines and highlight the
    ///   focused trip path.
    private func applyMapContext(for section: AppSection) {
        // Keep the rider's line set current (used by the line picker + .myTrains mode).
        let payloads = (tracker.activeTrackingPayload.map { [$0] } ?? []) + tracker.savedTrips
        mapController.myTrainsLineCodes = Set(payloads.compactMap { $0.lineCode })

        // The visible plan tab owns its corridor; a saved trip must not overwrite it.
        guard !appShellNavigation.isPresentingExpandedPlanTab else { return }
        if section == .union {
            mapController.lineMode = .all
            mapController.setFocusPath([], lineCode: nil)
            mapController.focusUnion()
            return
        }

        // My Trips owns its own line set after any plan tab or the Union network.
        mapController.lineMode = .myTrains

        if let payload = focusedPayload {
            mapController.setFocusPath(
                focusCoordinates(for: payload),
                lineCode: payload.lineCode
            )
            // A bus trip shows its stops, with the bus's departure at the first one.
            let isBus = payload.mode == "bus"
                || (GOLine.find(code: payload.lineCode) == nil && payload.lineCode?.first?.isNumber == true)
            if isBus, let route = payload.lineCode, let codes = payload.stopCodes, codes.count >= 2 {
                mapController.setBusStops(MapBusStop.stops(stopCodes: codes, route: route,
                                                           departure: payload.departureDate))
            }
        } else {
            mapController.setFocusPath([], lineCode: nil)
        }
    }

    private func focusCoordinates(for payload: TripReminderPayload) -> [CLLocationCoordinate2D] {
        let stopCodes: [String] = {
            if let stops = payload.stopCodes, stops.count >= 2 { return stops }
            if let corridor = corridorStopCodes(
                from: payload.fromCode,
                to: payload.toCode,
                lineCode: payload.lineCode
            ), corridor.count >= 2 {
                return corridor
            }
            return [payload.fromCode, payload.toCode]
        }()
        let fallback = stopCodes
            .compactMap { GOStation.station(forStopCode: $0) }
            .map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return GORailTrackShapes.corridorCoordinates(
            lineCode: payload.lineCode,
            fromCode: payload.fromCode,
            toCode: payload.toCode,
            fallback: fallback
        )
    }

    /// Stations along the GO line between endpoints (avoids a straight chord over water).
    private func corridorStopCodes(from: String, to: String, lineCode: String?) -> [String]? {
        let fromCode = GOStation.canonicalStopCode(for: from) ?? from.uppercased()
        let toCode = GOStation.canonicalStopCode(for: to) ?? to.uppercased()
        let codesToTry: [String] = {
            if let lineCode, !lineCode.isEmpty { return [lineCode.uppercased()] }
            if let fromStation = GOStation.station(forStopCode: fromCode) {
                return fromStation.lines
            }
            return []
        }()
        for code in codesToTry {
            let normalized = code.uppercased() == "GT" ? "KI" : code.uppercased()
            let stations = GOStation.stations(forLine: normalized)
            guard stations.count > 1,
                  let fromIndex = stations.firstIndex(where: { $0.stopCode.uppercased() == fromCode }),
                  let toIndex = stations.firstIndex(where: { $0.stopCode.uppercased() == toCode }),
                  fromIndex != toIndex else { continue }
            let range = fromIndex < toIndex ? fromIndex...toIndex : toIndex...fromIndex
            return stations[range].map(\.stopCode)
        }
        return nil
    }

    private static let mapControlsGapAboveSheet: CGFloat = 14

    /// Controls sit just above the sheet for medium/small detents; top-right when the sheet is large.
    private var mapControlsAlignment: Alignment {
        selectedDetent == .large ? .topTrailing : .bottomTrailing
    }

    private func mapControlsEdgeInsets(in geo: GeometryProxy) -> EdgeInsets {
        if selectedDetent == .large {
            return EdgeInsets(top: geo.safeAreaInsets.top + 8, leading: 0, bottom: 0, trailing: 0)
        }
        return EdgeInsets(
            top: 0,
            leading: 0,
            bottom: sheetCoverHeight(in: geo) + Self.mapControlsGapAboveSheet,
            trailing: 0
        )
    }

    /// Approximate height covered by the home chrome sheet (matches presentation detents).
    private func sheetCoverHeight(in geo: GeometryProxy) -> CGFloat {
        let h = geo.size.height
        if selectedDetent == Self.smallDetent {
            return 250
        }
        if selectedDetent == Self.mediumDetent {
            return h * 0.52
        }
        if selectedDetent == .large {
            return h * 0.92
        }
        return h * 0.52
    }

    private var mapFloatingControls: some View {
        VStack(spacing: 10) {
            transitMapsControl
            mapLayerControl
            circleControl("location.fill") { mapController.recenterOnUser() }
                .accessibilityLabel("Center on your location")
            if mapController.isMapForward && selectedDetent == Self.smallDetent {
                circleControl("arrow.up.left.and.arrow.down.right") { mapController.fitNetwork() }
                    .accessibilityLabel("Fit the network")
            }
        }
    }

    /// The map's own Settings button shows whenever the map does (sheet below full height).
    private var showsMapSettingsControl: Bool {
        !usesVerticalMapBar && selectedDetent != .large
    }

    private var mapSettingsControl: some View {
        circleControl("gear") {
            ShellHaptics.selection()
            appShellNavigation.isPresentingSettings = true
        }
        .accessibilityLabel("Settings")
    }

    private func circleControl(_ symbol: String, grouped: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            mapControlIcon(symbol, grouped: grouped)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func mapControlIcon(_ symbol: String, grouped: Bool) -> some View {
        let icon = Image(systemName: symbol)
            .font(.system(size: grouped ? 18 : 16, weight: .semibold))
            .foregroundStyle(ShellTheme.primaryText)
            .frame(width: grouped ? 54 : 44, height: 44)
            .contentShape(Rectangle())
        if grouped {
            icon
        } else {
            icon.shellGlassCircle()
        }
    }

    /// PDF reference maps (presented via appShellNavigation on the chrome sheet).
    private var transitMapsControl: some View {
        transitMapsMenu(grouped: false)
    }

    private func transitMapsMenu(grouped: Bool) -> some View {
        Menu {
            Section("Transit maps") {
                ForEach(TransitMapCatalog.all) { map in
                    Button {
                        appShellNavigation.presentTransitMap(map)
                    } label: {
                        Text(map.title)
                    }
                }
            }
        } label: {
            mapControlIcon("map.fill", grouped: grouped)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Transit maps")
    }

    /// Floating menu to switch the base map layer (standard / hybrid / satellite).
    private var mapLayerControl: some View {
        mapLayerMenu(grouped: false)
    }

    private func mapLayerMenu(grouped: Bool) -> some View {
        Menu {
            Picker("Map layer", selection: $mapController.mapStyleMode) {
                ForEach(ShellMapStyleMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbolName).tag(mode)
                }
            }
        } label: {
            mapControlIcon("square.stack.3d.up.fill", grouped: grouped)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change map layer")
    }

    /// Routes and Buses open halfway so the live map shows above them; Search opens
    /// tall for typing.
    private var planTabDetent: PresentationDetent {
        appShellNavigation.isPresentingFindTab ? .large : Self.mediumDetent
    }

    private func defaultDetent(for section: AppSection) -> PresentationDetent {
        section == .map ? Self.smallDetent : Self.mediumDetent
    }

    private func applyDetent(for section: AppSection) {
        withAnimation(.easeInOut(duration: 0.3)) {
            if appShellNavigation.isPresentingExpandedPlanTab {
                selectedDetent = planTabDetent
                mapController.isMapForward = false
                return
            }
            selectedDetent = defaultDetent(for: section)
            mapController.isMapForward = section == .map
        }
    }

    private func handleStationTap(_ station: MapStationPoint) {
        ShellHaptics.lightImpact()
        appShellNavigation.presentStationDetail(station)
    }

    private func applyPlanTabDetent() {
        withAnimation(.easeInOut(duration: 0.3)) {
            selectedDetent = appShellNavigation.isPresentingExpandedPlanTab
                ? planTabDetent
                : defaultDetent(for: selection)
        }
    }

    // MARK: - Phone vs iPad layouts

    private var iPhoneRootLayout: some View {
        ShellToolbarVerticalEdgeReader { edge in
            if edge != nil, #available(iOS 27.1, *) {
                // iPhone Duo: the map buttons join the system's vertical bar, stacked
                // under the status column on the display's edge.
                NavigationStack {
                    iPhoneMap
                        .toolbar { mapVerticalBarItems }
                        .toolbarVisibility(.visible, for: .navigationBar)
                }
                // Black map icons, matching the floating map buttons on other iPhones.
                .tint(ShellTheme.primaryText)
                .onAppear { usesVerticalMapBar = true }
            } else {
                iPhoneMap
                    .overlay {
                        if selectedDetent != .large {
                            GeometryReader { geo in
                                mapFloatingControls
                                    .padding(.trailing, 16)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mapControlsAlignment)
                                    .padding(mapControlsEdgeInsets(in: geo))
                                // Settings floats top-right, in line with the map buttons below.
                                // The overlay already sits below the status bar.
                                mapSettingsControl
                                    .padding(.trailing, 16)
                                    .padding(.top, 8)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            }
                            .transition(.opacity)
                        }
                    }
                    .onAppear { usesVerticalMapBar = false }
            }
        }
        .sheet(isPresented: $isHomeSheetPresented, onDismiss: restoreHomeSheet) {
            phoneHomeTabChrome
                .environment(\.shellStatusColumnInset, statusColumnInset)
                .environment(\.shellSettingsOnMap, showsMapSettingsControl)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
                .environmentObject(mapController)
                .presentationDetents(homeSheetDetents, selection: $selectedDetent)
                .presentationDragIndicator(.hidden)
                .presentationBackgroundInteraction(.enabled(upThrough: .large))
                .presentationBackground(ShellTheme.sheetBackground)
                .presentationContentInteraction(.resizes)
                .presentationCornerRadius(ShellTheme.sheetCornerRadius)
                .interactiveDismissDisabled()
                .appPreferredColorScheme()
        }
    }

    private var iPhoneMap: some View {
        ZStack {
            if isMapReady {
                ShellMapLayer(controller: mapController) { station in
                    handleStationTap(station)
                }
            } else {
                Color("SplashBackground")
            }
        }
        .ignoresSafeArea()
        .task {
            await Task.yield()
            isMapReady = true
        }
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .onAppear { statusColumnInset = geo.safeAreaInsets.trailing }
                    .onChange(of: geo.safeAreaInsets.trailing) { _, inset in statusColumnInset = inset }
                    // The map centres things above the sheet, so it needs the sheet's height.
                    .onChange(of: SheetCoverKey(detent: selectedDetent, height: geo.size.height), initial: true) {
                        mapController.sheetCoverHeight = sheetCoverHeight(in: geo)
                    }
            }
        }
    }

    /// The floating map buttons as bar items, so iPhone Duo stacks them in its vertical bar.
    @available(iOS 27.1, *)
    @ToolbarContentBuilder
    private var mapVerticalBarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Section("Transit maps") {
                    ForEach(TransitMapCatalog.all) { map in
                        Button(map.title) { appShellNavigation.presentTransitMap(map) }
                    }
                }
            } label: {
                Label("Transit maps", systemImage: "map.fill")
            }
            Menu {
                Picker("Map layer", selection: $mapController.mapStyleMode) {
                    ForEach(ShellMapStyleMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbolName).tag(mode)
                    }
                }
            } label: {
                Label("Change map layer", systemImage: "square.stack.3d.up.fill")
            }
            Button("Center on your location", systemImage: "location.fill") {
                mapController.recenterOnUser()
            }
            if mapController.isMapForward && selectedDetent == Self.smallDetent {
                Button("Fit the network", systemImage: "arrow.up.left.and.arrow.down.right") {
                    mapController.fitNetwork()
                }
            }
        }
        .axisBehavior(.verticalPreferred)
    }

    /// Keep native tabs at the bottom of the main sheet or floating panel.
    /// Detail sheets retain their own system bar placement.
    @ViewBuilder
    private var phoneHomeTabChrome: some View {
        if #available(iOS 27.1, *) {
            ShellMainTabChrome()
                .toolbarVerticalBehavior(.disabled)
        } else {
            ShellMainTabChrome()
        }
    }

    private func restoreHomeSheet() {
        // Recover from an unexpected UIKit dismissal during a map/sheet gesture.
        Task { @MainActor in
            await Task.yield()
            isHomeSheetPresented = true
        }
    }

    /// Wide layouts keep their native tabs inside the floating main panel.
    private var iPadRootLayout: some View {
        panelRootLayout
            .overlay {
                GeometryReader { geo in
                    tripDetailPane(in: geo)
                }
                .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .phone ? .vertical.union(.trailing) : [])
            }
            // Keep floating surfaces and orientation decisions tied to the window,
            // rather than the smaller area above the software keyboard. The
            // keyboard overlays the panels instead of lifting their tab bars.
            .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func widePanelWidth(in geo: GeometryProxy) -> CGFloat {
        let windowWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let sharesSpace = appShellNavigation.hasSecondaryPane
        let partialPhone = UIDevice.current.userInterfaceIdiom == .phone && isDuoPartiallyOpen
        if usesSingleDetailPane(in: geo) { return windowWidth - 36 }
        // Leave a gap between the two half-screen panels and their outer margins.
        if sharesSpace { return (windowWidth - 48) / 2 }
        let windowHeight = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        // Only the book pose (a wide window) puts the fold down the middle; in
        // tabletop it runs across, and the scrolling panel can span it.
        if partialPhone && windowWidth > windowHeight {
            // Half-open: stop short of the fold rather than straddling it.
            let leadingMargin = max(geo.safeAreaInsets.leading, 18)
            return windowWidth / 2 - leadingMargin - 12
        }
        return windowWidth * 0.60
    }

    private func usesSingleDetailPane(in geo: GeometryProxy) -> Bool {
        let windowWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        // Two readable panels need 356pt each, plus the outer margins and gap.
        // Keep the routes panel mounted behind details so closing or rotating
        // back to a wider window preserves its navigation and scroll position.
        return UIDevice.current.userInterfaceIdiom == .phone
            && appShellNavigation.hasSecondaryPane
            && windowWidth < 760
    }

    /// Wide-layout map actions sit above Settings at the bottom-right edge.
    private var wideMapControls: some View {
        VStack(spacing: 12) {
            groupedMapControls

            Button {
                ShellHaptics.selection()
                appShellNavigation.isPresentingSettings = true
            } label: {
                mapControlIcon("gear", grouped: true)
                    .frame(width: 44, height: 44)
                    .shellGlassCircle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")

        }
    }

    private var groupedMapControls: some View {
        VStack(spacing: 0) {
            transitMapsMenu(grouped: true)
            mapLayerMenu(grouped: true)
            circleControl("location.fill", grouped: true) { mapController.recenterOnUser() }
                .accessibilityLabel("Center on your location")
        }
        .padding(.vertical, 6)
        .frame(width: 56)
        .shellGlassCapsule()
    }

    private var panelRootLayout: some View {
        ZStack {
            if isMapReady {
                ShellMapLayer(controller: mapController) { station in
                    handleStationTap(station)
                }
            } else {
                Color("SplashBackground")
            }
        }
        .ignoresSafeArea()
        .task {
            await Task.yield()
            isMapReady = true
        }
        .overlay {
            GeometryReader { geo in
                wideMapControls
                    .padding(.trailing, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .opacity(appShellNavigation.hasSecondaryPane ? 0 : 1)
            }
            // Match the panel's window-bottom reference instead of stopping
            // above the bottom safe area.
            .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .phone ? [.bottom, .trailing] : .trailing)
        }
        .overlay {
            GeometryReader { geo in
                let panelWidth = widePanelWidth(in: geo)
                let isWidePhone = UIDevice.current.userInterfaceIdiom == .phone
                let panelHeight = max(0, geo.size.height - 28)
                HStack(alignment: .top, spacing: 0) {
                    if isPadSidePanelVisible {
                        VStack(spacing: 0) {
                            phoneHomeTabChrome
                                .environment(\.shellPanelCollapseAction, collapsePanel)
                                .environmentObject(settings)
                                .environmentObject(entitlementManager)
                                .environmentObject(appShellNavigation)
                                .environmentObject(mapController)
                                .appPreferredColorScheme()
                                .environment(\.horizontalSizeClass, .compact)
                                .ignoresSafeArea(.container, edges: isWidePhone ? .top : [])
                        }
                        .frame(width: panelWidth, height: isWidePhone ? panelHeight : nil)
                        .background(ShellTheme.sheetBackground)
                        .clipShape(ShellFloatingCardShape())
                        .overlay(
                            ShellFloatingCardShape()
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.24), radius: 22, x: 0, y: 8)
                        .animation(.spring(response: 0.35, dampingFraction: 0.85),
                                   value: appShellNavigation.hasSecondaryPane)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.top, isWidePhone ? 12 : geo.safeAreaInsets.top + 12)
                        // Keep the surface's bottom margin fixed behind the keyboard.
                        .padding(.bottom, 16)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                isPadSidePanelVisible = true
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "sidebar.leading")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("Routes & Trains")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(ShellTheme.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .shellGlassCapsule()
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.top, geo.safeAreaInsets.top + 16)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    Spacer(minLength: 0)
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85),
                           value: appShellNavigation.hasSecondaryPane)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(usesSingleDetailPane(in: geo) ? 0 : 1)
                .allowsHitTesting(!usesSingleDetailPane(in: geo))
                .accessibilityHidden(usesSingleDetailPane(in: geo))
                .background(alignment: .bottomLeading) {
                    // Keep the origin available when the panel is collapsed and
                    // a station sheet is opened directly from the map.
                    ShellIPadSheetAnchor()
                        .frame(width: panelWidth)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.bottom, 16)
                }
            }
            // Both phone panels share this full-window proposal and edge gaps.
            .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .phone ? .vertical.union(.trailing) : [])
        }
    }

    /// The secondary pane (Settings or trip detail) on the map side, iPad layout:
    /// the panel stays usable, and picking another trip there swaps what it shows.
    @ViewBuilder
    private func tripDetailPane(in geo: GeometryProxy) -> some View {
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        let trailingInset = isPhone ? 18 : geo.safeAreaInsets.trailing + 12
        let paneWidth = widePanelWidth(in: geo)
        ZStack(alignment: .topTrailing) {
            if appShellNavigation.hasSecondaryPane {
                ShellSecondaryPaneContent()
                    .environmentObject(settings)
                    .environmentObject(entitlementManager)
                    .environmentObject(appShellNavigation)
                    .environmentObject(mapController)
                    .environment(\.shellPaneCloseOnLeadingEdge, isPhone)
                    .environment(\.horizontalSizeClass, .compact)
                    .ignoresSafeArea(.container, edges: isPhone ? .top : [])
                    .frame(width: paneWidth, height: isPhone ? max(0, geo.size.height - 28) : nil)
                    .frame(maxHeight: .infinity)
                    .shellFloatingCard()
                    .padding(.trailing, trailingInset)
                    .padding(.top, isPhone ? 12 : geo.safeAreaInsets.top + 12)
                    .padding(.bottom, isPhone ? 16 : 12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appShellNavigation.hasSecondaryPane)
    }

    private func collapsePanel() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            isPadSidePanelVisible = false
        }
    }

}

// MARK: - Vertical bar edge (iPhone Duo)

/// Hands `content` the edge the system prefers for a vertical bar here (iOS 27.1+),
/// or nil where bars are always horizontal. Non-nil doesn't mean a bar is showing.
struct ShellToolbarVerticalEdgeReader<Content: View>: View {
    @ViewBuilder var content: (HorizontalEdge?) -> Content

    var body: some View {
        if #available(iOS 27.1, *) {
            Reader(content: content)
        } else {
            content(nil)
        }
    }

    @available(iOS 27.1, *)
    private struct Reader: View {
        @Environment(\.toolbarVerticalEdge) private var edge
        let content: (HorizontalEdge?) -> Content

        var body: some View { content(edge) }
    }
}

// MARK: - Bottom inset environment (legacy; native tab bar lives inside home sheet)

private struct ShellBottomInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var shellBottomInset: CGFloat {
        get { self[ShellBottomInsetKey.self] }
        set { self[ShellBottomInsetKey.self] = newValue }
    }
}

/// Observe posture changes without resizing for every hinge-angle update.
private struct ShellHingeWidthObserver: ViewModifier {
    @Binding var isPartiallyOpen: Bool

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                let partial = context.hinge?.status == .partiallyOpen
                guard partial != isPartiallyOpen else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    isPartiallyOpen = partial
                }
            }
        } else {
            content
        }
    }
}

/// Recomputes the sheet cover when the detent or window height changes.
private struct SheetCoverKey: Equatable {
    let detent: PresentationDetent
    let height: CGFloat
}
