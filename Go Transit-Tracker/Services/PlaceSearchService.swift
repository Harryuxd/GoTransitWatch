//
//  PlaceSearchService.swift
//  Go Transit-Tracker
//
//  Addresses and places from Apple Maps for Search. Only the typed text is sent:
//  results are limited to GO's service area, so the rider's location never is.
//

import Combine
import MapKit

struct PlaceSuggestion: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    fileprivate let completion: MKLocalSearchCompletion
}

@MainActor
final class PlaceSearchService: NSObject, ObservableObject {
    @Published private(set) var suggestions: [PlaceSuggestion] = []
    @Published private(set) var isSearching = false
    @Published private(set) var failed = false

    /// Niagara to Peterborough, Kitchener and Barrie to Oshawa.
    nonisolated static let serviceArea = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 43.72, longitude: -79.55),
        span: MKCoordinateSpan(latitudeDelta: 1.9, longitudeDelta: 2.9)
    )

    private let completer = MKLocalSearchCompleter()
    private var pending: Task<Void, Never>?
    private var query = ""

    override init() {
        super.init()
        completer.region = Self.serviceArea
        completer.regionPriority = .required
        completer.resultTypes = [.address, .pointOfInterest]
        completer.delegate = self
    }

    func search(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != query else { return }
        query = trimmed
        pending?.cancel()
        failed = false
        // Bus numbers and single letters aren't places.
        guard trimmed.count >= 3, trimmed.contains(where: \.isLetter) else {
            completer.queryFragment = ""
            suggestions = []
            isSearching = false
            return
        }
        isSearching = true
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            // The completer stays silent when the text hasn't changed.
            if self.completer.queryFragment == trimmed { self.completer.queryFragment = "" }
            self.completer.queryFragment = trimmed
        }
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> SearchPlace? {
        let exact = MKLocalSearch.Request(completion: suggestion.completion)
        var items = (try? await MKLocalSearch(request: exact).start().mapItems) ?? []
        // The same street exists in many towns and the first match isn't always the one
        // tapped, so ask again with the town spelled out before giving up.
        if Self.match(items.map(Self.towns), subtitle: suggestion.subtitle) == nil {
            let spelled = MKLocalSearch.Request()
            spelled.naturalLanguageQuery = "\(suggestion.title), \(suggestion.subtitle)"
            spelled.region = Self.serviceArea
            items = (try? await MKLocalSearch(request: spelled).start().mapItems) ?? []
        }
        // One result for the spelled-out address is it, whatever Apple calls the town.
        guard let index = Self.match(items.map(Self.towns), subtitle: suggestion.subtitle) ?? (items.count == 1 ? 0 : nil) else { return nil }
        let item = items[index]
        let point = item.placemark.coordinate
        return SearchPlace(name: suggestion.title, address: suggestion.subtitle,
                           latitude: point.latitude, longitude: point.longitude)
    }

    /// Suburbs such as Etobicoke can be the locality or only the sublocality.
    private static func towns(_ item: MKMapItem) -> [String] {
        [item.placemark.locality, item.placemark.subLocality].compactMap { $0 }
    }

    /// The first result in the suggestion's town. A suggestion that names no known
    /// town ("Canada") takes the first result.
    nonisolated static func match(_ localities: [[String]], subtitle: String) -> Int? {
        let text = SearchText.normalized(subtitle)
        if let index = localities.firstIndex(where: { names in
            names.contains { !$0.isEmpty && text.contains(SearchText.normalized($0)) }
        }) { return index }
        let namesTown = text.contains(" on") || text.contains(",")
        return namesTown || localities.isEmpty ? nil : 0
    }

    private func finish(_ results: [MKLocalSearchCompletion], for fragment: String) {
        guard fragment == query else { return }
        var seen = Set<String>()
        suggestions = results.compactMap { result in
            let id = "\(result.title)|\(result.subtitle)"
            guard seen.insert(id).inserted else { return nil }
            return PlaceSuggestion(id: id, title: result.title, subtitle: result.subtitle, completion: result)
        }
        isSearching = completer.isSearching
    }
}

extension PlaceSearchService: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { finish(completer.results, for: completer.queryFragment) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            guard !query.isEmpty, completer.queryFragment == query else { return }
            suggestions = []
            isSearching = false
            failed = (error as? MKError)?.code != .placemarkNotFound
        }
    }
}
