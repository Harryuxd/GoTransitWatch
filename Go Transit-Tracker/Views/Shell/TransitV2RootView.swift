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
/// (`.search`), UP Express, and the rightmost Find tab (`.find`).
enum ShellTab: Hashable {
    case section(AppSection)
    case search
    case upExpress
    /// Rightmost `role: .search` tab hosting the "Add Route" flow.
    case find
}

struct TransitV2RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel

    @Binding var selection: AppSection

    @ObservedObject private var tracker = TrainTrackingManager.shared
    @StateObject private var mapController = ShellMapController()
    @State private var isHomeSheetPresented = true
    @State private var selectedDetent: PresentationDetent = .large
    /// MapKit is expensive on first init — paint the sheet chrome first.
    @State private var isMapReady = false
    /// Home chrome sheet is always presented (Find My pattern); never dismissed.
    // Tall enough to clear the pinned header + tab bar and reveal ~1 train row.
    private static let smallDetent: PresentationDetent = .height(250)
    private static let mediumDetent: PresentationDetent = .fraction(0.52)
    private static let detents: Set<PresentationDetent> = [smallDetent, mediumDetent, .large]

    /// Plan-trip tab: no peek detent — medium is the floor, large is the default.
    private var homeSheetDetents: Set<PresentationDetent> {
        appShellNavigation.isPresentingExpandedPlanTab
            ? [Self.mediumDetent, .large]
            : Self.detents
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var isPadSidePanelVisible = true
    /// Window size and safe area, used to find the vertical bar's side column.
    @State private var windowMetrics: ShellWindowMetrics?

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
        .environment(\.shellUsesWideLayout, isPadLayout)
        .onChange(of: isPadLayout, initial: true) { _, isWide in
            appShellNavigation.showsTripDetailAsPane = isWide
        }
        .onChange(of: selection) { _, newValue in
            applyDetent(for: newValue)
            applyMapContext(for: newValue)
        }
        .onChange(of: appShellNavigation.isPresentingSearchTab) { _, _ in
            applyPlanTabDetent()
            if !appShellNavigation.isPresentingExpandedPlanTab { applyMapContext(for: selection) }
        }
        .onChange(of: appShellNavigation.isPresentingUPExpressTab) { _, _ in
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
        .onAppear {
            if appShellNavigation.isPresentingExpandedPlanTab {
                selectedDetent = .large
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
            mapController.fitNetwork()
            return
        }

        // My Trips owns its own line set after any plan tab or the Union network.
        mapController.lineMode = .myTrains

        if let payload = focusedPayload {
            mapController.setFocusPath(
                focusCoordinates(for: payload),
                lineCode: payload.lineCode
            )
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

    /// Stack sits just above the sheet for medium/small detents; top-right when the sheet is large.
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

    private func circleControl(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
    }

    /// PDF reference maps (presented via appShellNavigation on the chrome sheet).
    private var transitMapsControl: some View {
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
            Image(systemName: "map.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Transit maps")
    }

    /// Floating menu to switch the base map layer (standard / hybrid / satellite).
    private var mapLayerControl: some View {
        Menu {
            Picker("Map layer", selection: $mapController.mapStyleMode) {
                ForEach(ShellMapStyleMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbolName).tag(mode)
                }
            }
        } label: {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change map layer")
    }

    private func defaultDetent(for section: AppSection) -> PresentationDetent {
        section == .map ? Self.smallDetent : Self.mediumDetent
    }

    private func applyDetent(for section: AppSection) {
        withAnimation(.easeInOut(duration: 0.3)) {
            if appShellNavigation.isPresentingExpandedPlanTab {
                selectedDetent = .large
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
                ? .large
                : defaultDetent(for: selection)
        }
    }

    // MARK: - Phone vs iPad layouts

    private var iPhoneRootLayout: some View {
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
                mapFloatingControls
                    // Clears iPhone Duo's vertical status column; zero on other iPhones.
                    .padding(.trailing, geo.safeAreaInsets.trailing + 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mapControlsAlignment)
                    .padding(mapControlsEdgeInsets(in: geo))
            }
        }
        .sheet(isPresented: $isHomeSheetPresented, onDismiss: restoreHomeSheet) {
            ShellMainTabChrome(selection: $selection)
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

    private func restoreHomeSheet() {
        // Recover from an unexpected UIKit dismissal during a map/sheet gesture.
        Task { @MainActor in
            await Task.yield()
            isHomeSheetPresented = true
        }
    }

    /// Wide shell. Where bars run vertically (iPhone Duo) the tab bar sits on the
    /// window's edge over the map; elsewhere (iPad) it stays inside the panel.
    private var iPadRootLayout: some View {
        ShellToolbarVerticalEdgeReader { verticalBarEdge in
            Group {
                if verticalBarEdge != nil {
                    verticalBarRootLayout
                } else {
                    panelRootLayout
                }
            }
            .overlay {
                // With vertical bars the pane lives in the tab page beside the panel.
                if verticalBarEdge == nil {
                    GeometryReader { geo in
                        tripDetailPane(in: geo)
                    }
                }
            }
        }
    }

    private func widePanelWidth(in geo: GeometryProxy) -> CGFloat {
        min(420, max(380, geo.size.width * 0.40))
    }

    /// The TabView spans the window, so the system puts its vertical bar on the
    /// window's edge. Each tab draws its page as the map with the floating panel.
    private var verticalBarRootLayout: some View {
        GeometryReader { geo in
            // The panel takes the leading half and ends just short of the window's
            // center: on iPhone Duo that is the hinge, so neither the panel nor the
            // trip pane beside it ever straddles the fold.
            let windowWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
            let panelWidth = windowWidth / 2 - 6 - 18 - geo.safeAreaInsets.leading
            ShellMainTabChrome(selection: $selection)
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
                .environmentObject(mapController)
                .appPreferredColorScheme()
                .environment(\.shellTabPanelWidth, panelWidth)
                .background(alignment: .bottomLeading) {
                    ShellIPadSheetAnchor()
                        .frame(width: panelWidth)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.bottom, 16)
                }
        }
        .overlay {
            GeometryReader { geo in
                mapFloatingControls
                    // The trailing inset is the status column; the vertical bar sits below it.
                    .padding(.trailing, geo.safeAreaInsets.trailing + 20)
                    .padding(.top, geo.safeAreaInsets.top + 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .opacity(appShellNavigation.paneTripDetail == nil ? 1 : 0)
            }
        }
        .overlay {
            verticalBarSettingsButton
        }
    }

    /// Settings sits in the vertical bar's column, just under the status bar, so it
    /// is one tap away from every tab. The column is the window's side safe-area
    /// inset (the status bar and vertical bar share it), so the button follows the
    /// bar to whichever edge the system puts it on. `statusBarFrame` can't be used:
    /// it still reports a thin strip across the top on iPhone Duo.
    private var verticalBarSettingsButton: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .allowsHitTesting(false)
                .background(ShellWindowMetricsReader(metrics: $windowMetrics))
            if let metrics = windowMetrics, let columnX = metrics.sideColumnCenterX {
                Button {
                    ShellHaptics.selection()
                    appShellNavigation.isPresentingSettings = true
                } label: {
                    Label("Settings", systemImage: "gear")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .frame(width: 44, height: 44)
                        .shellGlassCircle()
                }
                .buttonStyle(.plain)
                .position(x: columnX, y: Self.verticalStatusClusterHeight + 10 + 22)
            }
        }
        .ignoresSafeArea()
    }

    /// Height of the vertical status cluster (time over Wi-Fi) at the top of the
    /// column. No API reports it, so this is measured on the iPhone Duo simulator.
    private static let verticalStatusClusterHeight: CGFloat = 100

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
                mapFloatingControls
                    .padding(.trailing, geo.safeAreaInsets.trailing + 20)
                    .padding(.top, geo.safeAreaInsets.top + 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .opacity(appShellNavigation.paneTripDetail == nil ? 1 : 0)
            }
        }
        .overlay {
            GeometryReader { geo in
                let panelWidth = widePanelWidth(in: geo)
                HStack(alignment: .top, spacing: 0) {
                    if isPadSidePanelVisible {
                        VStack(spacing: 0) {
                            iPadPanelTopHeader

                            ShellMainTabChrome(selection: $selection)
                                .environmentObject(settings)
                                .environmentObject(entitlementManager)
                                .environmentObject(appShellNavigation)
                                .environmentObject(mapController)
                                .appPreferredColorScheme()
                                .environment(\.horizontalSizeClass, .compact)
                        }
                        .frame(width: panelWidth)
                        .background(ShellTheme.sheetBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.24), radius: 22, x: 0, y: 8)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.top, geo.safeAreaInsets.top + 12)
                        // The overlay already receives the keyboard-reduced height.
                        // Including its keyboard safe-area inset here subtracts it twice.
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(alignment: .bottomLeading) {
                    // Keep the origin available when the panel is collapsed and
                    // a station sheet is opened directly from the map.
                    ShellIPadSheetAnchor()
                        .frame(width: panelWidth)
                        .padding(.leading, max(geo.safeAreaInsets.leading, 18))
                        .padding(.bottom, 16)
                }
            }
        }
    }

    /// Trip detail as a live second pane on the map side: the panel stays usable,
    /// and picking another trip there swaps what this pane shows.
    @ViewBuilder
    private func tripDetailPane(in geo: GeometryProxy) -> some View {
        let panelMaxX = max(geo.safeAreaInsets.leading, 18) + widePanelWidth(in: geo)
        // Asymmetric on iPhone Duo: the trailing inset is the status column and
        // vertical bar, so the pane stops short of it rather than mirroring the leading side.
        let trailingInset = geo.safeAreaInsets.trailing + 12
        let available = geo.size.width - panelMaxX - 12 - trailingInset
        let paneWidth = min(max(available, 320), 560)
        ZStack(alignment: .topTrailing) {
            if let trip = appShellNavigation.paneTripDetail {
                TripDetailSheet(selection: trip)
                    .id(trip.id)
                    .environmentObject(settings)
                    .environmentObject(entitlementManager)
                    .environmentObject(appShellNavigation)
                    .environmentObject(mapController)
                    .environmentObject(AlertsFeed.shared)
                    .environment(\.horizontalSizeClass, .compact)
                    .environment(\.shellTripDetailClose) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            appShellNavigation.closeTripDetailPane()
                        }
                    }
                    .fontDesign(.rounded)
                    .appPreferredColorScheme()
                    .shellPaywallHost()
                    .frame(width: paneWidth)
                    .frame(maxHeight: .infinity)
                    .background(ShellTheme.sheetBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: Color.black.opacity(0.24), radius: 22, x: 0, y: 8)
                    .padding(.trailing, trailingInset)
                    .padding(.top, geo.safeAreaInsets.top + 12)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appShellNavigation.paneTripDetail?.id)
    }

    private var iPadPanelTopHeader: some View {
        HStack {
            Capsule()
                .fill(Color.white.opacity(0.2))
                .frame(width: 38, height: 4)
            Spacer()
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isPadSidePanelVisible = false
                }
            } label: {
                Image(systemName: "sidebar.leading")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.06))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide routes panel")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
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

// MARK: - Window metrics

struct ShellWindowMetrics: Equatable {
    var size: CGSize
    var safeAreaInsets: UIEdgeInsets

    /// Center of the side column the status bar and vertical bar share: the wider
    /// of the two side insets. Nil when neither side has one.
    var sideColumnCenterX: CGFloat? {
        let leading = safeAreaInsets.left, trailing = safeAreaInsets.right
        guard max(leading, trailing) > 0 else { return nil }
        return trailing >= leading ? size.width - trailing / 2 : leading / 2
    }
}

/// Reports the hosting window's size and safe area insets.
private struct ShellWindowMetricsReader: UIViewRepresentable {
    @Binding var metrics: ShellWindowMetrics?

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        view.onChange = { newMetrics in
            if metrics != newMetrics { metrics = newMetrics }
        }
        return view
    }

    func updateUIView(_ uiView: ReaderView, context: Context) {}

    final class ReaderView: UIView {
        var onChange: ((ShellWindowMetrics) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        private func report() {
            guard let window else { return }
            let metrics = ShellWindowMetrics(size: window.bounds.size, safeAreaInsets: window.safeAreaInsets)
            DispatchQueue.main.async { [weak self] in self?.onChange?(metrics) }
        }
    }
}
