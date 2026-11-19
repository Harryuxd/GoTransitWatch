//
//  UPExpressViewModel.swift
//  Go Transit-Tracker
//
//  From/To UP Express schedule: GTFS OD trips + TripUpdates overlay, mapped to
//  GoTrip for shared cards. Alerts feed the Trips-style hub carousel.
//

import Foundation
import Combine

@MainActor
final class UPExpressViewModel: ObservableObject {
    @Published var fromStation: UPStation = .union
    @Published var toStation: UPStation = .pearson
    @Published var stations: [UPStation] = UPStation.bundledDefaults
    @Published var boardTrips: [UPBoardTrip] = []
    @Published var trips: [GoViewModel.GoTrip] = []
    @Published var alerts: [UPAlertItem] = []
    @Published var routeFare: FareQuote?
    @Published var isLoading = false
    @Published var error: String?
    @Published var isShowingCachedData = false
    @Published var lastUpdated: Date?
    @Published var selectedServiceDate: Date = Calendar.current.startOfDay(for: Date())

    private let service = UPExpressService.shared
    private let goService = GOTransitService.shared
    private let settings: AppSettings
    private var refreshTimer: Timer?
    private var loadGeneration = 0

    init() {
        self.settings = AppSettings.shared
    }

    var sameStation: Bool {
        fromStation.stopID == toStation.stopID
    }

    var fromGOStation: GOStation { fromStation.asGOStation() }
    var toGOStation: GOStation { toStation.asGOStation() }

    func swapStations() {
        let previousFrom = fromStation
        fromStation = toStation
        toStation = previousFrom
        Task { await loadBoard() }
    }

    func selectFrom(_ station: UPStation) {
        fromStation = station
        Task { await loadBoard() }
    }

    func selectTo(_ station: UPStation) {
        toStation = station
        Task { await loadBoard() }
    }

    func setSelectedServiceDate(_ date: Date) {
        selectedServiceDate = Calendar.current.startOfDay(for: date)
        Task { await loadBoard(forceScheduleRefresh: false) }
    }

    var viewingToday: Bool {
        Calendar.current.isDateInToday(selectedServiceDate)
    }

    /// Set loading state synchronously so a newly selected tab can render its
    /// skeleton before the first network request begins.
    func prepareInitialLoad() {
        guard trips.isEmpty else { return }
        isLoading = true
        error = nil
    }

    private static func fetchTripUpdates(
        _ service: UPExpressService,
        enabled: Bool
    ) async -> Result<UPGtfsRealtimeFeed, Error>? {
        guard enabled else { return nil }
        do { return .success(try await service.fetchTripUpdates()) } catch { return .failure(error) }
    }

    func loadBoard(forceScheduleRefresh: Bool = false) async {
        loadGeneration += 1
        let generation = loadGeneration

        prepareInitialLoad()
        error = nil

        if sameStation {
            boardTrips = []
            trips = []
            routeFare = nil
            isLoading = false
            return
        }

        do {
            let snapshot = try await service.loadSchedule(forceRefresh: forceScheduleRefresh)
            guard generation == loadGeneration else { return }

            let corridor = snapshot.stations.filter { UPStation.corridorOrder.contains($0.stopID) }
            if !corridor.isEmpty {
                stations = corridor.sorted {
                    let li = UPStation.corridorOrder.firstIndex(of: $0.stopID) ?? 99
                    let ri = UPStation.corridorOrder.firstIndex(of: $1.stopID) ?? 99
                    return li < ri
                }
                // Keep selection valid after GTFS names/coords refresh.
                if let matchedFrom = stations.first(where: { $0.stopID == fromStation.stopID }) {
                    fromStation = matchedFrom
                }
                if let matchedTo = stations.first(where: { $0.stopID == toStation.stopID }) {
                    toStation = matchedTo
                }
            }

            // Progressive first paint: when the board is empty, show the timetable
            // straight from the (already in-memory) snapshot, then layer live
            // delays on when the feeds land, instead of a skeleton until both
            // network round-trips finish.
            if trips.isEmpty {
                let scheduled = service.boardTrips(
                    snapshot: snapshot,
                    fromStopID: fromStation.stopID,
                    toStopID: toStation.stopID,
                    overlays: [:],
                    now: viewingToday ? Date() : evaluationDate(),
                    serviceDate: selectedServiceDate
                )
                if !scheduled.isEmpty {
                    boardTrips = scheduled
                    trips = scheduled.map { $0.asGoTrip() }
                    isShowingCachedData = true
                    isLoading = false
                }
            }

            // TripUpdates and Alerts are independent; fetch them together rather
            // than one after the other so rows appear a round-trip sooner.
            let service = self.service
            let wantsLive = viewingToday
            async let tripUpdates = Self.fetchTripUpdates(service, enabled: wantsLive)
            async let alertsFeed = try? await service.fetchAlerts()

            var overlays: [String: UPLiveTripOverlay] = [:]
            var usedLive = false
            switch await tripUpdates {
            case .success(let feed):
                overlays = service.overlays(from: feed)
                usedLive = true
            case .failure(let error):
                print("[UPExpress] TripUpdates failed: \(error.localizedDescription)")
            case nil:
                break
            }

            if let alertsFeed = await alertsFeed {
                alerts = service.alertItems(from: alertsFeed)
            } else {
                alerts = []
            }

            guard generation == loadGeneration else { return }

            let evaluationNow = viewingToday ? Date() : evaluationDate()

            let board = service.boardTrips(
                snapshot: snapshot,
                fromStopID: fromStation.stopID,
                toStopID: toStation.stopID,
                overlays: overlays,
                now: evaluationNow,
                serviceDate: selectedServiceDate
            )

            boardTrips = board
            trips = board.map { $0.asGoTrip() }
            lastUpdated = Date()
            isShowingCachedData = !usedLive
            isLoading = false
            error = nil

            async let fareTask: FareQuote? = loadFare(
                from: fromStation.stopID,
                to: toStation.stopID
            )
            let fare = await fareTask
            guard generation == loadGeneration else { return }
            routeFare = fare
        } catch {
            guard generation == loadGeneration else { return }
            isLoading = false
            if trips.isEmpty {
                self.error = error.localizedDescription
            } else {
                isShowingCachedData = true
            }
        }
    }

    /// Evaluation time for a future service day: the end of that day.
    private func evaluationDate() -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: selectedServiceDate))
            ?? selectedServiceDate
    }

    // MARK: - Prewarm

    /// Built at launch idle so the first UP Express tap adopts a ready model
    /// and an in-memory timetable instead of creating both on the tap.
    private static var prewarmed: UPExpressViewModel?

    static func prewarm() async {
        guard prewarmed == nil else { return }
        prewarmed = UPExpressViewModel()
        await UPExpressService.shared.warmFromDisk()
    }

    static func takePrewarmed() -> UPExpressViewModel {
        defer { prewarmed = nil }
        return prewarmed ?? UPExpressViewModel()
    }

    func startLiveRefresh() {
        guard viewingToday else { return }
        scheduleNextRefresh()
    }

    func stopLiveRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        loadGeneration += 1
    }

    func refreshAfterResume(previouslyActiveAt: Date, now: Date = Date()) async {
        stopLiveRefresh()
        selectedServiceDate = ScheduleResumePolicy.serviceDate(selected: selectedServiceDate,
            previouslyActiveAt: previouslyActiveAt, now: now)
        if Calendar.current.isDate(selectedServiceDate, inSameDayAs: now) {
            trips.removeAll { $0.arrivalDate <= now }
            boardTrips = []
        }
        await loadBoard(forceScheduleRefresh: true)
        if settings.autoRefreshDepartures { startLiveRefresh() }
    }

    private func scheduleNextRefresh() {
        refreshTimer?.invalidate()
        guard settings.autoRefreshDepartures else { return }

        refreshTimer = Timer.scheduledTimer(
            withTimeInterval: TransitDataCache.liveRefreshInterval,
            repeats: false
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.loadBoard()
                guard self.settings.autoRefreshDepartures else { return }
                self.scheduleNextRefresh()
            }
        }
    }

    private func loadFare(from: String, to: String) async -> FareQuote? {
        do {
            let response = try await goService.getFares(from: from, to: to)
            return response.primaryFare
        } catch {
            return nil
        }
    }
}
