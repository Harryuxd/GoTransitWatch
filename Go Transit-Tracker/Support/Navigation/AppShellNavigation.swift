//
//  AppShellNavigation.swift
//  Go Transit-Tracker
//
//  Root shell sections: My Trips, Trips, Tracking, Map, Settings.
//  Union live board is not a tab — Trips hub opens it as a sheet via focusUnion().
//

import SwiftUI
import Combine

enum AppSection: Int, CaseIterable, Hashable, Identifiable {
    case myTrains
    case trips
    case tracked
    case map
    case settings
    case union

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .myTrains: return String(localized: "My Trips")
        case .trips:    return String(localized: "Trips")
        case .tracked:  return String(localized: "Tracking")
        case .map:      return String(localized: "Map")
        case .settings: return String(localized: "Settings")
        case .union:    return "Union"
        }
    }

    var systemImage: String {
        switch self {
        case .myTrains: return "location.fill.viewfinder"
        case .trips:    return "tram.fill"
        case .tracked:  return "star.fill"
        case .map:      return "map"
        case .settings: return "gearshape"
        case .union:    return "building.columns.fill"
        }
    }

    /// Name of a custom (asset-catalog) template image to use for the tab icon
    /// instead of `systemImage`. Union uses the CN Tower glyph.
    var customTabImageName: String? {
        switch self {
        case .union: return "UnionTower"
        default:     return nil
        }
    }

    /// Primary sections in the current shell.
    static var visibleSections: [AppSection] {
        transitV2Sections
    }

    /// Tabs shown in the Transit V2 tab bar (between Routes and Buses).
    static var transitV2Sections: [AppSection] {
        transitV2SectionsBeforeBuses + transitV2SectionsAfterBuses
    }

    /// My Trips · Union (the Buses tab is inserted after Union in `ShellMainTabChrome`).
    static var transitV2SectionsBeforeBuses: [AppSection] {
        [.myTrains, .union]
    }

    /// Settings is no longer a standalone tab — it opens from a gear button in the
    /// rightmost Search tab (`ShellAddRouteFlow`).
    static var transitV2SectionsAfterBuses: [AppSection] {
        []
    }

    /// Tab-bar label in the V2 shell (e.g. Settings → “More”).
    var v2TabTitle: String {
        switch self {
        case .settings: return String(localized: "More")
        default: return title
        }
    }

    var v2TabSystemImage: String {
        switch self {
        case .settings: return "ellipsis"
        default: return systemImage
        }
    }
}

/// Full-screen surfaces the V2 shell can stack ABOVE the native tab bar.
/// The trip-detail case reuses `TripDetailSelection` so it can drive the
/// existing `TripDetailView` / new `TripDetailSheet` without a new model.
/// Routes uses `ShellTab.search` (regular tab); not an overlay here.
enum ShellOverlay: Identifiable, Hashable {
    case tripDetail(TripDetailSelection)
    case wrapped(year: Int)
    case serviceAlert(ServiceAlert)
    case serviceAlertsInbox
    case transitMap(TransitMapDocument)
    case stationDetail(MapStationPoint)
    /// Opened from Settings; shown on top of it in the wide layout's pane.
    case legalDocument(LegalDocument)
    case linesAndStations
    case busRoutes

    var id: String {
        switch self {
        case .tripDetail(let selection): return "trip-\(selection.id)"
        case .wrapped(let year): return "wrapped-\(year)"
        case .serviceAlert(let alert): return "alert-\(alert.id)"
        case .serviceAlertsInbox: return "alerts-inbox"
        case .transitMap(let map): return "map-\(map.id)"
        case .stationDetail(let station): return "station-\(station.id)"
        case .legalDocument(let document): return "legal-\(document.rawValue)"
        case .linesAndStations: return "lines-and-stations"
        case .busRoutes: return "bus-routes"
        }
    }
}

@MainActor
final class SettingsPresentationState: ObservableObject {
    @Published var isPresented = false
}

@MainActor
final class AppShellNavigationModel: ObservableObject {
    @Published var selectedSection: AppSection? = .myTrains
    /// Shell views read this directly; passing it down as a `@Binding` redraws the whole shell on every sheet update.
    var resolvedSelectedSection: AppSection {
        get { selectedSection ?? .myTrains }
        set { selectedSection = newValue }
    }
    /// When set, Trips opens Trip Detail for this Live Activity / deep-link trip.
    @Published var pendingTripDeepLink: PendingTripDeepLink?
    /// Union board presented as a sheet (no longer a root tab).
    @Published var isPresentingUnionBoard = false

    /// V2 shell overlay stack (trip detail / wrapped). Rendered above the native
    /// tab bar; the last element is the visible surface.
    @Published var shellOverlays: [ShellOverlay] = [] {
        didSet {
            if serviceAlertsInboxScope != nil, !shellOverlays.contains(.serviceAlertsInbox) {
                serviceAlertsInboxScope = nil
            }
        }
    }
    /// Set while the inbox was opened from a grouped notification: it lists only those alerts.
    @Published var serviceAlertsInboxScope: NotificationAlertScope?
    /// The update bus picker or What's New sheet; tab-local tours wait for both.
    @Published var isShowingWhatsNew = false

    /// Set by the root shell in the wide layout (iPhone Duo inner display, iPad):
    /// overlays and Settings show in a live pane beside the panel instead of as
    /// sheets, and opening another one replaces what the pane shows.
    @Published var usesSecondaryPane = false
    @Published var expandsSecondarySheetAfterClosing = false

    /// Preserve an expanded secondary surface when moving to the outer display.
    func updateSecondaryPaneLayout(isWide: Bool) {
        guard usesSecondaryPane != isWide else { return }
        expandsSecondarySheetAfterClosing = usesSecondaryPane && !isWide && hasSecondaryPane
        usesSecondaryPane = isWide
    }

    /// What the pane shows (wide layout): the top overlay. Nil in the phone layout.
    var paneOverlay: ShellOverlay? {
        usesSecondaryPane ? shellOverlays.last : nil
    }

    /// In the wide layout Settings also opens in the pane, ahead of any overlay.
    var showsSettingsInPane: Bool { usesSecondaryPane && isPresentingSettings }

    /// Whether the wide layout's secondary pane is showing anything.
    var hasSecondaryPane: Bool { showsSettingsInPane || paneOverlay != nil }

    /// Screens opened from inside the pane (a station from trip details, Service alerts
    /// from Settings) stack on top of it, so they open on the right at full height and
    /// closing one returns to what opened it. The pane shows the last one.
    @Published private(set) var paneStack: [ShellOverlay] = []

    /// In the wide layout, opens `overlay` on top of the pane and returns true.
    /// Elsewhere returns false so the caller presents its own sheet.
    @discardableResult
    func pushOntoPane(_ overlay: ShellOverlay) -> Bool {
        guard usesSecondaryPane, hasSecondaryPane else { return false }
        if paneStack.last != overlay { paneStack.append(overlay) }
        return true
    }

    func popPane() {
        if !paneStack.isEmpty { paneStack.removeLast() }
    }

    func closeSecondaryPane() {
        expandsSecondarySheetAfterClosing = false
        isPresentingSettings = false
        shellOverlays.removeAll()
        paneStack.removeAll()
    }

    /// True while the Routes tab (`ShellTab.search`) is the active tab.
    @Published var isPresentingSearchTab = false

    /// True while the Buses plan tab (`ShellTab.buses`) is active.
    @Published var isPresentingBusesTab = false

    /// Routes shows the UP Express board instead of GO trains. Not saved: a relaunch starts on GO trains.
    @Published var isShowingUPExpressInRoutes = false

    /// True while the rightmost Find tab (`ShellTab.find`) is active.
    @Published var isPresentingFindTab = false

    /// Observed only by the Settings sheet and the gear buttons, so opening Settings on
    /// the phone doesn't redraw every view that watches this model.
    let settingsPresentation = SettingsPresentationState()

    /// Separates Settings' paywall presenter from the covered tab chrome.
    var isPresentingSettings: Bool {
        get { settingsPresentation.isPresented }
        set {
            guard newValue != settingsPresentation.isPresented else { return }
            // The wide layout shows Settings in the pane, which the whole shell lays out.
            if usesSecondaryPane { objectWillChange.send() }
            settingsPresentation.isPresented = newValue
            if !paneStack.isEmpty { paneStack.removeAll() }
            if newValue { ShellOpenSignpost.beginSettingsOpen() }
        }
    }

    /// Routes, Buses, or Find — all use the taller plan-sheet detents.
    var isPresentingExpandedPlanTab: Bool {
        isPresentingSearchTab || isPresentingBusesTab || isPresentingFindTab
    }

    /// One-shot: expand the home chrome sheet to `.large` (e.g. deep links).
    @Published var prefersLargeHomeSheet = false

    /// One-shot: peek the home chrome at medium height (e.g. after adding to My Trips).
    @Published var prefersMediumHomeSheet = false

    /// Confirmation after saving a trip to My Trips.
    @Published var myTrainsAddedNotice: ShellMyTrainsAddedNotice?

    /// Transient offline action blocked notice (e.g. attempting to track a train while offline).
    @Published var offlineNotice: String?
    @Published var expiredTripNotice = false

    /// Section the shell should return to when the top overlay closes.
    @Published var overlayReturnSection: AppSection = .myTrains

    /// Selects the native search tab.
    func presentSearch() {
        isPresentingBusesTab = false
        isPresentingFindTab = false
        isPresentingSearchTab = true
        // Usually already built at launch; covers a day change or an evicted network.
        GOBusGTFSSchedule.prewarmToday()
    }

    func presentBuses() {
        isPresentingSearchTab = false
        isPresentingFindTab = false
        isPresentingBusesTab = true
    }

    /// Opens Routes on the UP Express board.
    func presentUPExpress() {
        presentSearch()
        isShowingUPExpressInRoutes = true
        prefersLargeHomeSheet = true
    }

    /// Bus route the Search tab should open on (e.g. tapped in a station's Buses tab).
    @Published var pendingBusRouteCode: String?

    /// Closes sheets and opens Search on a bus route so the rider can pick a stop.
    func openBusRouteInSearch(code: String) {
        clearOverlays()
        pendingBusRouteCode = code
        presentFind()
    }

    /// Selects the rightmost Find tab (Add Route flow).
    func presentFind() {
        isPresentingSearchTab = false
        isPresentingBusesTab = false
        isPresentingFindTab = true
    }

    func leavePlanTabs() {
        isPresentingSearchTab = false
        isPresentingBusesTab = false
        isPresentingFindTab = false
    }

    func presentTripDetail(_ selection: TripDetailSelection, source: AppAnalytics.TripDetailSource) {
        AppAnalytics.logScreenView(.tripDetail)
        AppAnalytics.logEvent(.tripDetailOpened(source: source, line: selection.trip.lineCode))
        if !ShellTripDetailPerfExperiment.blankSheet {
            TripDetailWarmCache.prefetch(selection: selection)
        }
        overlayReturnSection = selectedSection ?? .myTrains
        pushOverlay(.tripDetail(selection))
    }

    func presentStationDetail(_ station: MapStationPoint) {
        AppAnalytics.logScreenView(.departures)
        overlayReturnSection = selectedSection ?? .myTrains
        pushOverlay(.stationDetail(station))
    }

    func presentWrapped(year: Int) {
        overlayReturnSection = selectedSection ?? .myTrains
        pushOverlay(.wrapped(year: year))
    }

    func presentServiceAlert(_ alert: ServiceAlert) {
        overlayReturnSection = selectedSection ?? .myTrains
        pushOverlay(.serviceAlert(alert))
    }

    func presentServiceAlertsInbox(scope: NotificationAlertScope? = nil) {
        serviceAlertsInboxScope = scope
        pushOverlay(.serviceAlertsInbox)
    }

    func presentTransitMap(_ map: TransitMapDocument) {
        overlayReturnSection = selectedSection ?? .myTrains
        pushOverlay(.transitMap(map))
    }

    func pushOverlay(_ overlay: ShellOverlay) {
        if shellOverlays.last == overlay { return }
        expandsSecondarySheetAfterClosing = false
        if usesSecondaryPane {
            // One pane: replace whatever it shows (Settings or another overlay).
            isPresentingSettings = false
            shellOverlays.removeAll()
            paneStack.removeAll()
        }
        shellOverlays.append(overlay)
    }

    func popOverlay() {
        guard !shellOverlays.isEmpty else { return }
        shellOverlays.removeLast()
        if shellOverlays.isEmpty { expandsSecondarySheetAfterClosing = false }
    }

    func clearOverlays() {
        expandsSecondarySheetAfterClosing = false
        shellOverlays.removeAll()
    }

    func openRoute(fromCode: String, toCode: String, settings: AppSettings) {
        let from = GOStation.canonicalStopCode(for: fromCode) ?? fromCode.uppercased()
        let to = GOStation.canonicalStopCode(for: toCode) ?? toCode.uppercased()
        selectedSection = .myTrains
        isPresentingBusesTab = false
        isPresentingFindTab = false
        isPresentingSearchTab = true
        isShowingUPExpressInRoutes = false
        settings.lastFromStopCode = from
        settings.lastToStopCode = to

        NotificationCenter.default.post(
            name: SharedDefaults.widgetRouteRequestedNotification,
            object: nil,
            userInfo: [
                "fromCode": from,
                "toCode": to,
            ]
        )
    }

    func openTrip(_ pending: PendingTripDeepLink, focusSection: AppSection = .trips) {
        let from = GOStation.canonicalStopCode(for: pending.fromCode) ?? pending.fromCode.uppercased()
        let to = GOStation.canonicalStopCode(for: pending.toCode) ?? pending.toCode.uppercased()
        let normalized = PendingTripDeepLink(
            fromCode: from,
            toCode: to,
            tripNumber: pending.tripNumber,
            departDate: pending.departDate,
            arrivalDate: pending.arrivalDate,
            lineCode: pending.lineCode,
            lineName: pending.lineName,
            platformText: pending.platformText,
            serviceMode: pending.serviceMode,
            isSharedTrip: pending.isSharedTrip,
            focusTripServiceAlerts: pending.focusTripServiceAlerts
        )
        selectedSection = focusSection
        // Trip detail resolves from/to from the pending payload — do not rewrite the Trips home route.
        pendingTripDeepLink = normalized
        NotificationCenter.default.post(
            name: .tripDetailDeepLinkOpened,
            object: nil,
            userInfo: ["tripNumber": normalized.tripNumber ?? ""]
        )
    }

    func consumePendingTripDeepLink() -> PendingTripDeepLink? {
        let value = pendingTripDeepLink
        pendingTripDeepLink = nil
        return value
    }

    func focusSchedule() {
        selectedSection = .myTrains
        isPresentingSearchTab = true
    }

    func focusMyTrains() {
        selectedSection = .myTrains
    }

    /// Saves UX: jump to My Trips tab, expand sheet, show toast (detail opens from toast / saved row).
    func notifyAddedToMyTrains(selection: TripDetailSelection) {
        selectedSection = .myTrains
        leavePlanTabs()
        prefersMediumHomeSheet = true
        myTrainsAddedNotice = ShellMyTrainsAddedNotice(tripDetailSelection: selection)
    }

    func dismissMyTrainsAddedNotice() {
        myTrainsAddedNotice = nil
    }

    /// Notifies the rider that an action (such as tracking a train) cannot be performed while offline.
    func notifyOfflineActionBlocked(message: String = "Cannot track trains while offline") {
        offlineNotice = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            await MainActor.run {
                if self.offlineNotice == message {
                    self.offlineNotice = nil
                }
            }
        }
    }

    func dismissOfflineNotice() {
        offlineNotice = nil
    }

    /// Opens the Union live board sheet (reachable from the Trips hub card).
    func focusUnion() {
        isPresentingUnionBoard = true
    }

    /// Switches to the Tracked tab (reachable from the Trips hub tracking card).
    func focusTracked() {
        selectedSection = .tracked
    }
}

/// The map + side-panel shell runs whenever the window is regular width: iPad,
/// and the iPhone Duo inner display. Decided by available space, never by device.
func usesWideShellLayout(_ horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
    horizontalSizeClass == .regular
}

private struct ShellUsesWideLayoutKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by the root shell. The side panel forces a compact size class on its
    /// content, so views inside it read this to know the window itself is wide.
    var shellUsesWideLayout: Bool {
        get { self[ShellUsesWideLayoutKey.self] }
        set { self[ShellUsesWideLayoutKey.self] = newValue }
    }
}

func activeBinding(_ binding: Binding<Bool>, when isActive: Bool) -> Binding<Bool> {
    Binding(
        get: { isActive && binding.wrappedValue },
        set: { newValue in
            if isActive {
                binding.wrappedValue = newValue
            }
        }
    )
}

enum IPadPolish {
    static let railWidth: CGFloat = 372
    static let panelSpacing: CGFloat = 28
    static let cardSpacing: CGFloat = 22
    static let cardPadding: CGFloat = 22
    static let cardCornerRadius: CGFloat = 28
    static let quietCardCornerRadius: CGFloat = 24
    static let sidePanelWidth: CGFloat = 360
    static let sectionSpacing: CGFloat = 14
    static let shadowColor = Color.black.opacity(0.18)
    static let shadowRadius: CGFloat = 18
    static let shadowYOffset: CGFloat = 6
}
