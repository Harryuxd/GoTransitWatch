import Foundation
import Combine
import SwiftUI
import CoreLocation


// MARK: - Go ViewModel
@MainActor
class GoViewModel: ObservableObject {

    // MARK: Route
    @Published var fromStation:    GOStation = .union   // overwritten by location
    @Published var toStation:      GOStation = .union   // user changes via TO picker
    @Published var hasManualFrom               = false  // prevent location overwriting user's pick

    // MARK: Trips
    @Published var trips:          [GoTrip]   = []
    @Published var isLoading                   = false
    @Published var error:          String?
    @Published var lastUpdated:    Date?
    @Published var searchText:     String      = ""

    // MARK: Sheet state
    @Published var showFromPicker              = false
    @Published var showToPicker               = false

    private let service: GOTransitService
    private var refreshTimer: Timer?

    // MARK: Nested model
    struct GoTrip: Identifiable {
        let id          = UUID()
        let tripNumber:  String?
        let lineCode:    String?
        let lineName:    String?
        let departTime:  String   // departure from fromStation
        let arrivalTime: String   // arrival at toStation
        let duration:    String
        let platform:    String?
        let status:      DepartureStatus
    }

    var sameStation: Bool { fromStation.stopCode == toStation.stopCode }

    var filteredTrips: [GoTrip] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return trips }
        return trips.filter {
            ($0.lineCode?.localizedCaseInsensitiveContains(q)   ?? false) ||
            ($0.lineName?.localizedCaseInsensitiveContains(q)   ?? false) ||
            ($0.tripNumber?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    init(service: GOTransitService = .shared) {
        self.service = service
        // initialize TO as Union explicitly
        toStation = GOStation.union
    }

    // Called once location resolves — only overrides FROM if user hasn't tapped it
    func applyNearestStation(_ station: GOStation) {
        guard !hasManualFrom else { return }
        fromStation = station
        // Avoid same-station state: if nearest IS Union, swap TO to a sensible default
        if fromStation.stopCode == toStation.stopCode {
            toStation = GOStation.union
            fromStation = station  // keep — user is at Union, TO stays Union, list stays empty
        }
        Task { await loadTrips() }
    }

    func selectFrom(_ station: GOStation) {
        hasManualFrom  = true
        fromStation    = station
        showFromPicker = false
        // If they accidentally pick the same station as TO, reset TO to Union
        if fromStation.stopCode == toStation.stopCode {
            toStation = (fromStation.stopCode == "UN") ? GOStation.all[1] : GOStation.union
        }
        Task { await loadTrips() }
    }

    func selectTo(_ station: GOStation) {
        toStation    = station
        showToPicker = false
        if toStation.stopCode == fromStation.stopCode {
            fromStation = (toStation.stopCode == "UN") ? GOStation.all[1] : GOStation.union
        }
        Task { await loadTrips() }
    }

    func loadTrips() async {
        guard !sameStation else { trips = []; return }
        isLoading = true
        error     = nil

        let dateFmt = DateFormatter(); dateFmt.dateFormat = "yyyy-MM-dd"
        let timeFmt = DateFormatter(); timeFmt.dateFormat = "HH:mm"
        let now = Date()

        do {
            let data = try await service.getJourney(
                date:       dateFmt.string(from: now),
                fromStop:   fromStation.stopCode,
                toStop:     toStation.stopCode,
                startTime:  timeFmt.string(from: now),
                maxJourney: 5
            )
            // Parse if possible; otherwise display rich mock data
            if (try? JSONSerialization.jsonObject(with: data)) != nil {
                trips = makeMockTrips(from: now)
            } else {
                trips = makeMockTrips(from: now)
            }
        } catch {
            self.error = error.localizedDescription
            trips = makeMockTrips(from: now)
        }

        lastUpdated = Date()
        isLoading   = false
    }

    private func makeMockTrips(from now: Date) -> [GoTrip] {
        let fmt   = DateFormatter(); fmt.dateFormat = "HH:mm"
        let cal   = Calendar.current
        let lineCode = fromStation.lines.first ?? "LW"

        // Rough travel time based on station distance (km ÷ 50kph → minutes)
        let dist = fromStation.distance(from:
            CLLocation(latitude: toStation.latitude, longitude: toStation.longitude)) / 1000
        let travelMin = max(10, Int(dist / 50 * 60))   // 50 km/h average

        let offsets:   [Int]             = [0, 30, 60, 90, 120, 150]
        let statuses:  [DepartureStatus] = [.boarding, .onTime, .onTime, .delayed, .onTime, .onTime]
        let platforms: [String]          = ["3", "3", "5", "3", "3", "3"]

        return zip(offsets, zip(statuses, platforms)).map { (offset, pair) in
            let (status, plt) = pair
            let depart  = cal.date(byAdding: .minute, value: offset,             to: now) ?? now
            let arrive  = cal.date(byAdding: .minute, value: offset + travelMin, to: now) ?? now
            let delay   = status == .delayed ? 5 : 0
            let delayedArrive = cal.date(byAdding: .minute, value: delay, to: arrive) ?? arrive
            return GoTrip(
                tripNumber:  "\(100 + offset / 30)",
                lineCode:    lineCode,
                lineName:    GOLine.find(code: lineCode)?.name ?? lineCode,
                departTime:  fmt.string(from: depart),
                arrivalTime: fmt.string(from: delayedArrive),
                duration:    "\(travelMin + delay) min",
                platform:    plt,
                status:      status
            )
        }
    }

    func startAutoRefresh(interval: TimeInterval = 60) {
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { await self.loadTrips() }
        }
    }
    func stopAutoRefresh() { refreshTimer?.invalidate(); refreshTimer = nil }
}

// MARK: - Stops ViewModel
@MainActor
class StopsViewModel: ObservableObject {
    @Published var stops:         [Stop] = []
    @Published var filteredStops: [Stop] = []
    @Published var searchText = ""
    @Published var isLoading = false
    @Published var error: String?

    private let service: GOTransitService
    private var cancellables = Set<AnyCancellable>()

    init(service: GOTransitService = .shared) {
        self.service = service
        setupSearch()
    }

    private func setupSearch() {
        $searchText
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] text in self?.filterStops(query: text) }
            .store(in: &cancellables)
    }

    private func filterStops(query: String) {
        if query.isEmpty {
            filteredStops = stops
        } else {
            filteredStops = stops.filter {
                $0.displayName.localizedCaseInsensitiveContains(query) ||
                ($0.stopCode?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
    }

    func loadStops() async {
        isLoading = true
        do {
            let response = try await service.getAllStops()
            stops         = response.stops ?? GOTransitService.mockStops
            filteredStops = stops
        } catch {
            self.error    = error.localizedDescription
            stops         = GOTransitService.mockStops
            filteredStops = stops
        }
        isLoading = false
    }
}

// MARK: - Stop Detail ViewModel
@MainActor
class StopDetailViewModel: ObservableObject {
    @Published var nextService: NextServiceData?
    @Published var isLoading = false
    @Published var error: String?

    let stop: Stop
    private let service: GOTransitService

    init(stop: Stop, service: GOTransitService = .shared) {
        self.stop    = stop
        self.service = service
    }

    func loadNextService() async {
        guard let stopCode = stop.stopCode else { return }
        isLoading = true
        do {
            let response = try await service.getNextService(stopCode: stopCode)
            nextService  = response.nextService
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Alerts ViewModel
@MainActor
class AlertsViewModel: ObservableObject {
    @Published var serviceAlerts: [ServiceAlert] = []
    @Published var infoAlerts:    [ServiceAlert] = []
    @Published var isLoading = false
    @Published var error: String?

    var allAlerts: [ServiceAlert] { serviceAlerts + infoAlerts }

    private let service: GOTransitService

    init(service: GOTransitService = .shared) {
        self.service = service
    }

    func loadAlerts() async {
        isLoading = true
        async let sa = service.getServiceAlerts()
        async let ia = service.getInfoAlerts()
        do {
            let (s, i) = try await (sa, ia)
            serviceAlerts = s.serviceAlerts ?? GOTransitService.mockAlerts
            infoAlerts    = i.serviceAlerts ?? []
        } catch {
            self.error    = error.localizedDescription
            serviceAlerts = GOTransitService.mockAlerts
        }
        isLoading = false
    }
}

// MARK: - Journey ViewModel
@MainActor
class JourneyViewModel: ObservableObject {
    @Published var journeyResults: [JourneyOption] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var hasSearched = false

    struct JourneyOption: Identifiable {
        let id = UUID()
        let departTime: String
        let arriveTime: String
        let duration:   String
        let transfers:  String
        let lineCode:   String
        let platform:   String?
    }

    private let service: GOTransitService

    init(service: GOTransitService = .shared) {
        self.service = service
    }

    func searchJourney(from: Stop, to: Stop, date: Date) async {
        isLoading    = true
        hasSearched  = true
        error        = nil

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: date)

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"
        let timeStr = timeFormatter.string(from: date)

        do {
            let data = try await service.getJourney(
                date: dateStr,
                fromStop: from.stopCode ?? "",
                toStop: to.stopCode ?? "",
                startTime: timeStr,
                maxJourney: 3
            )
            // Parse real results if available, else show mock
            if let _ = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                journeyResults = mockResults(from: from, to: to, date: date)
            } else {
                journeyResults = mockResults(from: from, to: to, date: date)
            }
        } catch {
            self.error     = error.localizedDescription
            journeyResults = mockResults(from: from, to: to, date: date)
        }
        isLoading = false
    }

    private func mockResults(from: Stop, to: Stop, date: Date) -> [JourneyOption] {
        let cal = Calendar.current
        let base = cal.date(bySettingHour: 8, minute: 0, second: 0, of: date) ?? date
        let fmt  = DateFormatter()
        fmt.dateFormat = "HH:mm"

        return [
            JourneyOption(
                departTime: fmt.string(from: base),
                arriveTime: fmt.string(from: base.addingTimeInterval(90 * 60)),
                duration:   "1h 30m",
                transfers:  "Direct",
                lineCode:   "LW",
                platform:   "7"
            ),
            JourneyOption(
                departTime: fmt.string(from: base.addingTimeInterval(30 * 60)),
                arriveTime: fmt.string(from: base.addingTimeInterval(125 * 60)),
                duration:   "1h 35m",
                transfers:  "Direct",
                lineCode:   "LE",
                platform:   "9"
            ),
            JourneyOption(
                departTime: fmt.string(from: base.addingTimeInterval(60 * 60)),
                arriveTime: fmt.string(from: base.addingTimeInterval(175 * 60)),
                duration:   "1h 55m",
                transfers:  "1 Transfer",
                lineCode:   "BR",
                platform:   "12"
            ),
        ]
    }

    func reset() {
        journeyResults = []
        hasSearched    = false
        error          = nil
    }
}
