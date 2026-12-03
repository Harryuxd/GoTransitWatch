//
//  GOStationPageService.swift
//  Go Transit-Tracker
//
//  Fetches official GO Transit station detail pages and extracts the embedded
//  __NEXT_DATA__ payload (address, parking, contacts, richer amenities). Basic
//  shelter / washroom / bike / bench flags prefer Metrolinx GTFS
//  `stop_amenities.txt` via GOStopAmenitiesCatalog; this page fills the gaps.
//
//  Models are `nonisolated` so the page actor can decode/parse off the default
//  MainActor isolation used by this target.
//

import Foundation

// MARK: - Snapshot models

/// Cached, Codable slice of gotransit.com station page props.
nonisolated struct GOStationPageSnapshot: Codable, Hashable, Sendable {
    let stopCode: String
    let info: GOStationPageInfo?
    let parkingLots: [GOStationParkingLot]
    let amenities: [GOStationAmenity]
    let facilityFlags: [GOStationFacilityFlag]
    let connectingTransit: [String]
    let ticketSaleHours: [String]
    let contacts: [GOStationContact]
    let pageURL: String
    let savedAt: Date
}

nonisolated struct GOStationPageInfo: Codable, Hashable, Sendable {
    let code: String?
    let name: String?
    let transportType: String?
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let locationType: String?
    let isBusAccessible: Bool?
    let isTrainAccessible: Bool?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case name = "Name"
        case transportType = "TransportType"
        case address = "Address"
        case latitude = "Latitude"
        case longitude = "Longitude"
        case locationType = "LocationType"
        case isBusAccessible = "IsBussAccessible"
        case isTrainAccessible = "IsTrainAccessible"
    }
}

nonisolated struct GOStationParkingLot: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(code ?? name)-\(spotCount ?? 0)" }
    let code: String?
    let name: String
    let spotCount: Int?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case type = "Type"
        case parkSpots = "ParkSpots"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decodeIfPresent(String.self, forKey: .code)
        let type = try container.decodeIfPresent(String.self, forKey: .type)
        name = type ?? code ?? "Parking"
        spotCount = try container.decodeIfPresent(Int.self, forKey: .parkSpots)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(code, forKey: .code)
        try container.encode(name, forKey: .type)
        try container.encodeIfPresent(spotCount, forKey: .parkSpots)
    }

    init(code: String?, name: String, spotCount: Int?) {
        self.code = code
        self.name = name
        self.spotCount = spotCount
    }
}

nonisolated struct GOStationAmenity: Codable, Hashable, Identifiable, Sendable {
    var id: String { component ?? text }
    let component: String?
    let text: String

    enum CodingKeys: String, CodingKey {
        case component, text
    }
}

nonisolated struct GOStationFacilityFlag: Codable, Hashable, Identifiable, Sendable {
    var id: String { key }
    let key: String
    let isAvailable: Bool
    let description: String

    var displayLabel: String {
        if let known = Self.knownLocalizedLabel(for: key) {
            return known
        }
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return Self.fallbackLabel(for: key)
    }

    var systemImage: String {
        Self.icon(for: key)
    }

    static func knownLocalizedLabel(for key: String) -> String? {
        switch key {
        case "hasAccessibility", "HasAccessibility": return String(localized: "Accessible", comment: "Station amenity indicating accessible service")
        case "HasAtm": return String(localized: "ATM", comment: "Station facility chip: ATM")
        case "HasElevator": return String(localized: "Elevators", comment: "Station facility chip: elevators")
        case "HasBikeRack": return String(localized: "Bike racks", comment: "Station amenity chip: bike racks")
        case "HasWifi": return String(localized: "Wi‑Fi", comment: "Station facility chip: Wi-Fi")
        case "HasWaitingRoom": return String(localized: "Waiting room", comment: "Station facility chip: waiting room")
        case "HasPublicWashroom": return String(localized: "Washrooms", comment: "Station amenity chip: washrooms")
        case "HasCarpool": return String(localized: "Carpool", comment: "Station facility chip: carpool")
        case "HasReservedParking": return String(localized: "Reserved parking", comment: "Station facility chip: reserved parking")
        case "HasKissAndRide": return String(localized: "Kiss & Ride", comment: "Station facility chip: Kiss & Ride")
        case "HasTicketVendingMachine": return String(localized: "Ticket vending", comment: "Station facility chip: ticket vending machine")
        case "HasPrestoTicketVendingMachine": return String(localized: "PRESTO TVM", comment: "Station facility chip: PRESTO ticket vending machine")
        case "HasSelfServeReloadMachine": return String(localized: "PRESTO reload", comment: "Station facility chip: PRESTO self-serve reload machine")
        case "HasBusTrainShelter": return String(localized: "Shelters", comment: "Station facility chip: shelters")
        case "HasPayPhone": return String(localized: "Pay phones", comment: "Station facility chip: pay phones")
        case "HasViaRail": return String(localized: "VIA Rail", comment: "Connecting carrier name: VIA Rail")
        case "HasContactlessPayment": return String(localized: "Contactless payment", comment: "Station facility chip: contactless payment")
        case "HasTaxiStand": return String(localized: "Taxi stand", comment: "Station facility chip: taxi stand")
        case "HasHeatedShelter": return String(localized: "Heated shelter", comment: "Station facility chip: heated shelter")
        case "HasFoodBeverageSales": return String(localized: "Food & beverage", comment: "Station facility chip: food and beverage sales")
        case "HasBench": return String(localized: "Benches", comment: "Station amenity chip: benches")
        case "HasZipCar": return "Zipcar"
        case "HasPcExpress": return "PC Express"
        default: return nil
        }
    }

    static func fallbackLabel(for key: String) -> String {
        if let known = knownLocalizedLabel(for: key) {
            return known
        }
        return key
            .replacingOccurrences(of: "Has", with: "")
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
    }

    static func icon(for key: String) -> String {
        switch key {
        case "hasAccessibility", "HasAccessibility": return "figure.roll"
        case "HasAtm": return "banknote"
        case "HasElevator": return "arrow.up.arrow.down.circle"
        case "HasBikeRack": return "bicycle"
        case "HasWifi": return "wifi"
        case "HasWaitingRoom": return "sofa"
        case "HasPublicWashroom": return "toilet"
        case "HasCarpool": return "car.2"
        case "HasReservedParking": return "parkingsign.circle"
        case "HasKissAndRide": return "car.side"
        case "HasTicketVendingMachine", "HasPrestoTicketVendingMachine": return "ticket"
        case "HasSelfServeReloadMachine": return "creditcard"
        case "HasBusTrainShelter", "HasHeatedShelter": return "house"
        case "HasPayPhone": return "phone"
        case "HasViaRail": return "tram"
        case "HasContactlessPayment": return "wave.3.right"
        case "HasTaxiStand": return "car.circle"
        case "HasFoodBeverageSales": return "cup.and.saucer"
        case "HasBench": return "chair"
        case "HasZipCar": return "car"
        default: return "checkmark.circle"
        }
    }
}

nonisolated struct GOStationContact: Codable, Hashable, Identifiable, Sendable {
    var id: String { "\(serviceName ?? "")-\(servicePhone ?? "")-\(serviceCode ?? "")" }
    let serviceName: String?
    let servicePhone: String?
    let serviceWebsite: String?
    let serviceCode: String?

    enum CodingKeys: String, CodingKey {
        case serviceName = "ServiceName"
        case servicePhone = "ServicePhone"
        case serviceWebsite = "ServiceWebsite"
        case serviceCode = "ServiceCode"
    }

    var displayName: String {
        let name = serviceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { return name }
        return "GO Transit Customer Care"
    }
}

// MARK: - Service

nonisolated enum GOStationPageError: LocalizedError, Sendable {
    case invalidURL
    case badResponse
    case missingNextData
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid GO Transit station URL."
        case .badResponse: return "GO Transit station page could not be loaded."
        case .missingNextData: return "Station details were missing from the GO page."
        case .decodeFailed: return "Station details could not be parsed."
        }
    }
}

nonisolated enum GOStationPageService {
    static let shared = GOStationPageServiceActor()

    nonisolated static func pageURL(stopCode: String) -> URL? {
        let slug = stopCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !slug.isEmpty else { return nil }
        // The older find-a-station-or-stop alias can return a Next.js fallback
        // shell with empty pageProps to native URLSession clients.
        return URL(string: "https://www.gotransit.com/en/find-a-station/\(slug)/station-details")
    }

    nonisolated static func facilitiesURL(stopCode: String) -> URL? {
        pageURL(stopCode: stopCode)?.deletingLastPathComponent().appendingPathComponent("facilities-services-fare-sales")
    }
}

actor GOStationPageServiceActor {
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.httpAdditionalHeaders = [
            "User-Agent": "GOTransitWatch/1.0 (iOS; station details)"
        ]
        self.session = URLSession(configuration: config)
    }

    func fetchStationPage(stopCode: String) async throws -> GOStationPageSnapshot {
        let code = stopCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let url = GOStationPageService.pageURL(stopCode: code) else {
            throw GOStationPageError.invalidURL
        }

        do {
            return try await fetchSnapshot(url: url, code: code)
        } catch GOStationPageError.missingNextData {
            // GO's independently cached tabs occasionally serve a loading shell
            // on one tab only. The official facilities tab carries the same
            // station details; identity validation applies to this source too.
            guard let facilities = GOStationPageService.facilitiesURL(stopCode: code) else { throw GOStationPageError.invalidURL }
            return try await fetchSnapshot(url: facilities, code: code)
        }
    }

    private func fetchSnapshot(url: URL, code: String) async throws -> GOStationPageSnapshot {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw GOStationPageError.badResponse
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw GOStationPageError.badResponse
        }

        return try Self.parseSnapshot(html: html, stopCode: code, pageURL: url.absoluteString)
    }

    /// Extracts `__NEXT_DATA__` JSON and maps the fields we care about.
    nonisolated static func parseSnapshot(
        html: String,
        stopCode: String,
        pageURL: String,
        savedAt: Date = Date()
    ) throws -> GOStationPageSnapshot {
        guard let jsonText = extractNextDataJSON(from: html),
              let jsonData = jsonText.data(using: .utf8) else {
            throw GOStationPageError.missingNextData
        }

        let root: NextDataRoot
        do {
            root = try JSONDecoder().decode(NextDataRoot.self, from: jsonData)
        } catch {
            throw GOStationPageError.decodeFailed
        }

        let pageProps = root.props.pageProps
        guard let details = pageProps.stationDetails, let info = details.stationInfo,
              info.code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == stopCode.uppercased() else {
            // A 200 loading shell (or another station's page) is not a valid
            // empty station. Never replace useful cached facilities with it.
            throw GOStationPageError.missingNextData
        }

        let parking = (details.parkingInfo ?? []).map {
            GOStationParkingLot(code: $0.code, name: $0.type ?? $0.code ?? "Parking", spotCount: $0.parkSpots)
        }

        let amenities = (details.amenities ?? []).compactMap { item -> GOStationAmenity? in
            let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return nil }
            return GOStationAmenity(component: item.component, text: text)
        }

        let flags = Self.parseFacilityFlags(pageProps.facilities)
        let contacts = (details.stationContactDetails ?? []).filter {
            ($0.servicePhone?.isEmpty == false) || ($0.serviceName?.isEmpty == false)
        }.map {
            GOStationContact(
                serviceName: $0.serviceName,
                servicePhone: $0.servicePhone,
                serviceWebsite: $0.serviceWebsite,
                serviceCode: $0.serviceCode
            )
        }

        return GOStationPageSnapshot(
            stopCode: stopCode,
            info: info,
            parkingLots: parking,
            amenities: amenities,
            facilityFlags: flags,
            connectingTransit: details.connectingTransit ?? [],
            ticketSaleHours: details.ticketSale ?? [],
            contacts: contacts,
            pageURL: pageURL,
            savedAt: savedAt
        )
    }

    nonisolated private static func extractNextDataJSON(from html: String) -> String? {
        guard let startRange = html.range(of: "<script id=\"__NEXT_DATA__\" type=\"application/json\">") else {
            return nil
        }
        let after = html[startRange.upperBound...]
        guard let endRange = after.range(of: "</script>") else { return nil }
        return String(after[..<endRange.lowerBound])
    }

    nonisolated private static func parseFacilityFlags(_ raw: [String: FacilityValueDTO]?) -> [GOStationFacilityFlag] {
        guard let raw else { return [] }
        return raw.compactMap { key, value in
            guard value.isAvailable else { return nil }
            return GOStationFacilityFlag(
                key: key,
                isAvailable: true,
                description: value.descriptionText
            )
        }
        .sorted { $0.displayLabel.localizedCaseInsensitiveCompare($1.displayLabel) == .orderedAscending }
    }
}

// MARK: - Private DTOs for __NEXT_DATA__

nonisolated private struct NextDataRoot: Decodable, Sendable {
    let props: NextDataProps
}

nonisolated private struct NextDataProps: Decodable, Sendable {
    let pageProps: NextDataPageProps
}

nonisolated private struct NextDataPageProps: Decodable, Sendable {
    let stationDetails: StationDetailsDTO?
    let facilities: [String: FacilityValueDTO]?
}

nonisolated private struct StationDetailsDTO: Decodable, Sendable {
    let stationInfo: GOStationPageInfo?
    let amenities: [AmenityDTO]?
    let parkingInfo: [ParkingDTO]?
    let connectingTransit: [String]?
    let ticketSale: [String]?
    let stationContactDetails: [ContactDTO]?

    enum CodingKeys: String, CodingKey {
        case stationInfo = "StationInfo"
        case amenities = "Amenities"
        case parkingInfo = "ParkingInfo"
        case connectingTransit = "ConnectingTransit"
        case ticketSale = "TicketSale"
        case stationContactDetails = "StationContactDetails"
    }
}

nonisolated private struct AmenityDTO: Decodable, Sendable {
    let component: String?
    let text: String?
}

nonisolated private struct ParkingDTO: Decodable, Sendable {
    let code: String?
    let type: String?
    let parkSpots: Int?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case type = "Type"
        case parkSpots = "ParkSpots"
    }
}

nonisolated private struct ContactDTO: Decodable, Sendable {
    let serviceName: String?
    let servicePhone: String?
    let serviceWebsite: String?
    let serviceCode: String?

    enum CodingKeys: String, CodingKey {
        case serviceName = "ServiceName"
        case servicePhone = "ServicePhone"
        case serviceWebsite = "ServiceWebsite"
        case serviceCode = "ServiceCode"
    }
}

/// Facilities values arrive as `{ "Value": true, "Description": "…" }` or rarely a bare bool.
nonisolated private struct FacilityValueDTO: Decodable, Sendable {
    let isAvailable: Bool
    let descriptionText: String

    init(from decoder: Decoder) throws {
        if let object = try? decoder.container(keyedBy: CodingKeys.self) {
            if let bool = try object.decodeIfPresent(Bool.self, forKey: .value) {
                isAvailable = bool
            } else if let number = try object.decodeIfPresent(Int.self, forKey: .value) {
                isAvailable = number != 0
            } else {
                isAvailable = false
            }
            descriptionText = (try object.decodeIfPresent(String.self, forKey: .description)) ?? ""
            return
        }

        if let bool = try? decoder.singleValueContainer().decode(Bool.self) {
            isAvailable = bool
            descriptionText = ""
            return
        }

        isAvailable = false
        descriptionText = ""
    }

    enum CodingKeys: String, CodingKey {
        case value = "Value"
        case description = "Description"
    }
}
