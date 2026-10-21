import Foundation
import CoreLocation

//
//  GOStations.swift
//  Go Transit-Tracker
//
//  Rail stations keyed by Metrolinx Open Data `LocationCode` values.
//  Legacy in-app codes (UV/LV/BP/…) map through `canonicalStopCode` so old
//  saves and Live Activity payloads still resolve to the right stop.
//

// MARK: - GO Station

/// A named GO Transit station with coordinates and the line(s) that serve it.
///
/// Marked `nonisolated` (the app target's default actor isolation is `MainActor`)
/// so this pure value model — its memberwise init, `displayName`, `transient(...)`,
/// etc. — can be built and read from off-main contexts (widgets, Live Activity,
/// `RouteStopsProvider`/`GOStopSearchCatalog` search) without actor-isolation errors.
nonisolated struct GOStation: Identifiable, Hashable {
    let id = UUID()
    let stopCode: String
    let name: String
    let latitude: Double
    let longitude: Double
    /// GO line codes that stop here (KI / ST / … — not station codes).
    let lines: [String]
    /// Metrolinx `LocationType` when this endpoint came from the stop-search catalog
    /// (e.g. "Bus Terminal", "Bus Stop"). `nil` for the bundled/rail catalog.
    var locationType: String? = nil

    var displayName: String { name }

    /// Whether this endpoint has real geographic coordinates. Bus stops selected via
    /// the search catalog are coord-less (`/Stop/All` omits lat/long), so map + GPS
    /// features must be guarded on this.
    var hasCoordinates: Bool {
        latitude.isFinite && longitude.isFinite && (abs(latitude) > 0.01 || abs(longitude) > 0.01)
    }

    /// True for bus-only endpoints (bus stops / terminals with no train service).
    var isBusOnlyStop: Bool {
        guard let type = locationType?.lowercased() else { return false }
        return type.contains("bus") && !type.contains("train")
    }

    /// A synthesized endpoint from the stop-search catalog (bus terminals,
    /// bus stops). Automatically resolves known terminal coordinates so the map and
    /// distance calculation work for bus corridors.
    static func transient(code: String, name: String, locationType: String?) -> GOStation {
        let coords = GOStationTerminalCoordinates.coordinate(forCode: code, name: name)
        return GOStation(
            stopCode: code,
            name: name,
            latitude: coords?.latitude ?? .nan,
            longitude: coords?.longitude ?? .nan,
            lines: [],
            locationType: locationType
        )
    }

    /// Station name for picker menus — drops Metrolinx’s trailing “ GO” suffix.
    var contextMenuName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix(" GO") {
            return String(trimmed.dropLast(3))
        }
        return trimmed
    }

    /// Tight route titles (e.g. “Union” not “Union Station”).
    var routeHeadlineName: String {
        GOStation.compactGlanceStationName(contextMenuName)
    }

}

// MARK: - Scheduled platform formatting

enum ScheduledPlatformFormatting {
    /// e.g. `"2 · Scheduled"` → `"2"` for pattern / chip resolution.
    static func platformNumber(fromCorridorDefault raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let range = trimmed.range(of: "·") {
            let left = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            return left.isEmpty ? nil : left
        }
        return trimmed
    }
}

nonisolated extension GOStation {
    /// Extra-short labels for Home Screen widgets (e.g. “Brampton” not “Brampton Innovation District”).
    var widgetShortName: String {
        switch stopCode.uppercased() {
        case "BR": return "Brampton"
        default:
            return routeHeadlineName
                .replacingOccurrences(of: " Innovation District", with: "")
        }
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: location)
    }

    func distanceString(from location: CLLocation?) -> String? {
        guard let location else { return nil }
        let km = distance(from: location) / 1_000
        return km < 1
            ? String(format: "%.0f m", km * 1_000)
            : String(format: "%.1f km", km)
    }

    static func == (lhs: GOStation, rhs: GOStation) -> Bool { lhs.stopCode == rhs.stopCode }
    func hash(into hasher: inout Hasher) { hasher.combine(stopCode) }
}

// MARK: - Terminal Coordinates

/// Every `/Stop/All` code → lat/long, bundled from the GO GTFS `stops.txt` because
/// `/Stop/All` itself carries no coordinates. App bundle only; widgets get `nil`.
nonisolated enum GOStopCoordinateDirectory: Sendable {
    private struct Payload: Decodable {
        let coordinates: [String: [Double]]
    }

    private static let byCode: [String: (latitude: Double, longitude: Double)] = {
        guard let url = Bundle.main.url(forResource: "go-stop-coordinates", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return [:] }
        return payload.coordinates.compactMapValues { pair in
            pair.count == 2 ? (pair[0], pair[1]) : nil
        }
    }()

    static func coordinate(forCode code: String) -> (latitude: Double, longitude: Double)? {
        guard !code.isEmpty else { return nil }
        if let hit = byCode[code] { return hit }
        if let number = Int(code) { return byCode[String(format: "%05d", number)] }
        return nil
    }
}

/// Fallback / known coordinates for major bus terminals, transit centres, and university hubs
/// where Metrolinx `/Stop/All` does not supply lat/long.
nonisolated enum GOStationTerminalCoordinates: Sendable {
    static func coordinate(forCode code: String?, name: String?) -> (latitude: Double, longitude: Double)? {
        let codeUpper = code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let nameLower = name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        if let exact = GOStopCoordinateDirectory.coordinate(forCode: codeUpper) {
            return exact
        }

        // 1. Direct code matches for major terminals
        switch codeUpper {
        // Yorkdale Bus Terminal
        case "00225", "08032", "00224", "08031", "YKT":
            return (43.7258, -79.4522)
        // Bramalea Bus Terminal / City Centre
        case "00201", "08041", "02728", "08040", "00223":
            return (43.7144, -79.7212)
        // Union Station Bus Terminal (USBT)
        case "00001", "00002", "00003", "00004", "00005", "00006", "00007", "00008", "00009", "00010", "USBT":
            return (43.6440, -79.3769)
        // Square One Bus Terminal
        case "00015", "00016", "08001":
            return (43.5932, -79.6436)
        // Finch Bus Terminal
        case "00018", "00019", "08003":
            return (43.7820, -79.4150)
        // York Mills Bus Terminal
        case "00021", "00022":
            return (43.7441, -79.4067)
        // Highway 407 Bus Terminal
        case "00345", "00346":
            return (43.7836, -79.5235)
        // Scarborough Centre Bus Terminal
        case "00011", "00012":
            return (43.7744, -79.2578)
        // Richmond Hill Centre
        case "00025", "00026":
            return (43.8394, -79.4253)
        // Kipling Bus Terminal
        case "00029", "00030":
            return (43.6366, -79.5361)
        // Brampton Gateway Terminal
        case "00221", "00222":
            return (43.6606, -79.7369)
        // McMaster University
        case "00041", "00042":
            return (43.2620, -79.9174)
        // University of Waterloo
        case "00051", "00052":
            return (43.4738, -80.5401)
        // Pearson Airport Terminal 1
        case "00033", "00034":
            return (43.6817, -79.6128)
        default:
            break
        }

        // 2. Keyword matches in name
        if nameLower.contains("yorkdale") {
            return (43.7258, -79.4522)
        }
        if nameLower.contains("bramalea bus") || nameLower.contains("bramalea city") || nameLower.contains("bramalea terminal") {
            return (43.7144, -79.7212)
        }
        if nameLower.contains("bramalea") {
            return (43.7050, -79.7143) // Bramalea GO
        }
        if nameLower.contains("square one") || nameLower.contains("city centre transit") {
            return (43.5932, -79.6436)
        }
        if nameLower.contains("finch bus") || nameLower.contains("finch terminal") || nameLower.contains("finch station") {
            return (43.7820, -79.4150)
        }
        if nameLower.contains("york mills") {
            return (43.7441, -79.4067)
        }
        if nameLower.contains("407") {
            return (43.7836, -79.5235)
        }
        if nameLower.contains("scarborough centre") || nameLower.contains("scarborough town") {
            return (43.7744, -79.2578)
        }
        if nameLower.contains("richmond hill centre") {
            return (43.8394, -79.4253)
        }
        if nameLower.contains("kipling bus") || nameLower.contains("kipling terminal") {
            return (43.6366, -79.5361)
        }
        if nameLower.contains("brampton gateway") || nameLower.contains("shoppers world") {
            return (43.6606, -79.7369)
        }
        if nameLower.contains("mcmaster") {
            return (43.2620, -79.9174)
        }
        if nameLower.contains("waterloo") {
            return (43.4738, -80.5401)
        }
        if nameLower.contains("laurier") {
            return (43.4751, -80.5284)
        }
        if nameLower.contains("pearson") || nameLower.contains("terminal 1") {
            return (43.6817, -79.6128)
        }
        if nameLower.contains("union") && nameLower.contains("bus") {
            return (43.6440, -79.3769)
        }

        // 3. Fallback: match against bundled rail stations if the name contains the station name
        for station in GOStation.bundled {
            let stnLower = station.name.lowercased()
                .replacingOccurrences(of: " go", with: "")
                .replacingOccurrences(of: " station", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !stnLower.isEmpty && nameLower.contains(stnLower) {
                return (station.latitude, station.longitude)
            }
        }

        return nil
    }
}

// MARK: - Code normalization

/// Pure stop-code aliases. Marked `nonisolated` so Live Activity / widget code
/// (default isolation is MainActor in the app target) can canonicalize off-main.
nonisolated enum GOStationStopCodes: Sendable {
    /// Maps any known alias (legacy app code or schedule code) → Metrolinx LocationCode.
    /// Official codes pass through unchanged.
    static func canonical(for rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        let code = rawCode
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard !code.isEmpty else { return nil }

        switch code {
        // Lakeshore West
        case "MM": return "MI"   // Mimico (legacy)
        case "LB": return "LO"   // Long Branch (legacy)
        case "PC": return "PO"   // Port Credit (legacy)

        // Lakeshore East
        case "EL": return "EG"   // Eglinton (legacy)
        case "PI": return "PIN"  // Pickering (legacy)

        // Kitchener
        case "WN", "WE": return "WE"  // Weston
        case "BR2", "BE": return "BE" // Bramalea
        case "BP", "BR": return "BR"  // Brampton Innovation District
        case "MO": return "MO"   // Mount Pleasant
        case "GT", "GE": return "GE" // Georgetown

        // Barrie
        case "DP", "DW": return "DW" // Downsview Park
        case "EW", "EA": return "EA" // East Gwillimbury
        case "BS": return "BA"   // Barrie South (legacy BS)

        // Richmond Hill
        case "OC", "OL": return "OL" // Old Cummer
        case "GY", "GO": return "GO" // Gormley

        // Stouffville — the Live Activity UV/LV bug lived here
        case "KN", "KE": return "KE" // Kennedy
        case "UV", "UI": return "UI" // Unionville (UV was never a Metrolinx code)
        case "CN", "CE": return "CE" // Centennial
        case "SV", "ST": return "ST" // Stouffville
        case "LV", "LI": return "LI" // Old Elm (ex-Lincolnville); LV was never Metrolinx

        // Milton
        case "DX", "DI": return "DI" // Dixie
        case "CV", "CO": return "CO" // Cooksville
        case "SS", "SR": return "SR" // Streetsville
        case "MW", "ME": return "ME" // Meadowvale
        case "LG": return "LS"   // Lisgar (legacy LG; LS is official)

        default:
            return code
        }
    }
}

nonisolated extension GOStation {
    /// Maps any known alias (legacy app code or schedule code) → Metrolinx LocationCode.
    /// Forwards to `GOStationStopCodes` so MainActor isolation on `GOStation` cannot leak.
    nonisolated static func canonicalStopCode(for rawCode: String?) -> String? {
        GOStationStopCodes.canonical(for: rawCode)
    }

    /// One-hop rewrite for codes persisted before Metrolinx alignment.
    /// Run once on upgrade — needed where legacy and official codes collide (MP/ML/LS/BA).
    static func migratePersistedStopCode(_ rawCode: String) -> String {
        switch rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "MP": return "MO"  // was Mount Pleasant; MP is now Maple
        case "ML": return "MP"  // was Maple; ML is now Milton
        case "MT": return "ML"  // was Milton
        case "LS": return "LA"  // was Langstaff; LS is now Lisgar
        case "LG": return "LS"  // was Lisgar
        case "BA": return "AD"  // was “Barrie” (Allandale); BA is now Barrie South
        case "BS": return "BA"  // was Barrie South
        default:
            return canonicalStopCode(for: rawCode) ?? rawCode.uppercased()
        }
    }

    /// App / UI code → Metrolinx Schedule API path segment (same after alignment).
    static func scheduleStopCode(for rawCode: String) -> String {
        canonicalStopCode(for: rawCode) ?? rawCode.uppercased()
    }
}

// MARK: - Full Station List

nonisolated extension GOStation {
    /// Bundled Metrolinx-aligned rail list — seed / offline fallback for `StationCatalog`.
    nonisolated static let bundled: [GOStation] = [

        // ── Hub ──────────────────────────────────────────────────────────
        GOStation(stopCode: "UN", name: "Union Station GO",
                  latitude: 43.644503, longitude: -79.380321,
                  lines: ["LW", "LE", "KI", "BR", "RH", "ST", "MI"]),

        // ── Lakeshore West ───────────────────────────────────────────────
        GOStation(stopCode: "EX", name: "Exhibition GO",
                  latitude: 43.635921, longitude: -79.419121, lines: ["LW"]),
        GOStation(stopCode: "MI", name: "Mimico GO",
                  latitude: 43.616215, longitude: -79.497524, lines: ["LW"]),
        GOStation(stopCode: "LO", name: "Long Branch GO",
                  latitude: 43.591519, longitude: -79.546344, lines: ["LW"]),
        GOStation(stopCode: "PO", name: "Port Credit GO",
                  latitude: 43.556114, longitude: -79.587081, lines: ["LW"]),
        GOStation(stopCode: "CL", name: "Clarkson GO",
                  latitude: 43.513307, longitude: -79.633516, lines: ["LW"]),
        GOStation(stopCode: "OA", name: "Oakville GO",
                  latitude: 43.455415, longitude: -79.681907, lines: ["LW"]),
        GOStation(stopCode: "BO", name: "Bronte GO",
                  latitude: 43.416771, longitude: -79.722288, lines: ["LW"]),
        GOStation(stopCode: "AP", name: "Appleby GO",
                  latitude: 43.379511, longitude: -79.761138, lines: ["LW"]),
        GOStation(stopCode: "BU", name: "Burlington GO",
                  latitude: 43.341227, longitude: -79.809096, lines: ["LW"]),
        GOStation(stopCode: "AL", name: "Aldershot GO",
                  latitude: 43.312853, longitude: -79.855062, lines: ["LW"]),
        GOStation(stopCode: "HA", name: "Hamilton GO Centre",
                  latitude: 43.253115, longitude: -79.869267, lines: ["LW"]),
        GOStation(stopCode: "WR", name: "West Harbour GO",
                  latitude: 43.266817, longitude: -79.866204, lines: ["LW"]),
        GOStation(stopCode: "CF", name: "Confederation GO",
                  latitude: 43.241925, longitude: -79.760308, lines: ["LW"]),
        GOStation(stopCode: "SCTH", name: "St. Catharines GO",
                  latitude: 43.147418, longitude: -79.254962, lines: ["LW"]),
        GOStation(stopCode: "NI", name: "Niagara Falls GO",
                  latitude: 43.108968, longitude: -79.064235, lines: ["LW"]),

        // ── Lakeshore East ───────────────────────────────────────────────
        GOStation(stopCode: "DA", name: "Danforth GO",
                  latitude: 43.686270, longitude: -79.300249, lines: ["LE"]),
        GOStation(stopCode: "SC", name: "Scarborough GO",
                  latitude: 43.717040, longitude: -79.254989, lines: ["LE"]),
        GOStation(stopCode: "EG", name: "Eglinton GO",
                  latitude: 43.739443, longitude: -79.232102, lines: ["LE"]),
        GOStation(stopCode: "GU", name: "Guildwood GO",
                  latitude: 43.754903, longitude: -79.198122, lines: ["LE"]),
        GOStation(stopCode: "RO", name: "Rouge Hill GO",
                  latitude: 43.780191, longitude: -79.130264, lines: ["LE"]),
        GOStation(stopCode: "PIN", name: "Pickering GO",
                  latitude: 43.831625, longitude: -79.084638, lines: ["LE"]),
        GOStation(stopCode: "AJ", name: "Ajax GO",
                  latitude: 43.848268, longitude: -79.041586, lines: ["LE"]),
        GOStation(stopCode: "WH", name: "Whitby GO",
                  latitude: 43.864853, longitude: -78.938176, lines: ["LE"]),
        GOStation(stopCode: "OS", name: "Durham College Oshawa GO",
                  latitude: 43.870208, longitude: -78.886897, lines: ["LE"]),

        // ── Kitchener ────────────────────────────────────────────────────
        GOStation(stopCode: "BL", name: "Bloor GO",
                  latitude: 43.657023, longitude: -79.450011, lines: ["KI"]),
        GOStation(stopCode: "MD", name: "Mount Dennis GO",
                  latitude: 43.687333, longitude: -79.487175, lines: ["KI"]),
        GOStation(stopCode: "WE", name: "Weston GO",
                  latitude: 43.700419, longitude: -79.513563, lines: ["KI"]),
        GOStation(stopCode: "ET", name: "Etobicoke North GO",
                  latitude: 43.706327, longitude: -79.563512, lines: ["KI"]),
        GOStation(stopCode: "MA", name: "Malton GO",
                  latitude: 43.704851, longitude: -79.638215, lines: ["KI"]),
        GOStation(stopCode: "BE", name: "Bramalea GO",
                  latitude: 43.702031, longitude: -79.688657, lines: ["KI"]),
        GOStation(stopCode: "BR", name: "Brampton Innovation District GO",
                  latitude: 43.687141, longitude: -79.762955, lines: ["KI"]),
        GOStation(stopCode: "MO", name: "Mount Pleasant GO",
                  latitude: 43.675150, longitude: -79.822249, lines: ["KI"]),
        GOStation(stopCode: "GE", name: "Georgetown GO",
                  latitude: 43.655501, longitude: -79.919105, lines: ["KI"]),
        GOStation(stopCode: "AC", name: "Acton GO",
                  latitude: 43.633850, longitude: -80.034090, lines: ["KI"]),
        GOStation(stopCode: "GL", name: "Guelph Central GO",
                  latitude: 43.544229, longitude: -80.246694, lines: ["KI"]),
        GOStation(stopCode: "KI", name: "Kitchener GO",
                  latitude: 43.455760, longitude: -80.493175, lines: ["KI"]),
        GOStation(stopCode: "SF", name: "Stratford GO",
                  latitude: 43.364442, longitude: -80.975519, lines: ["KI"]),

        // ── Barrie ───────────────────────────────────────────────────────
        GOStation(stopCode: "DW", name: "Downsview Park GO",
                  latitude: 43.753632, longitude: -79.478365, lines: ["BR"]),
        GOStation(stopCode: "RU", name: "Rutherford GO",
                  latitude: 43.838535, longitude: -79.498286, lines: ["BR"]),
        GOStation(stopCode: "MP", name: "Maple GO",
                  latitude: 43.859458, longitude: -79.507141, lines: ["BR"]),
        GOStation(stopCode: "KC", name: "King City GO",
                  latitude: 43.920024, longitude: -79.526989, lines: ["BR"]),
        GOStation(stopCode: "AU", name: "Aurora GO",
                  latitude: 44.000734, longitude: -79.459863, lines: ["BR"]),
        GOStation(stopCode: "NE", name: "Newmarket GO",
                  latitude: 44.060120, longitude: -79.459973, lines: ["BR"]),
        GOStation(stopCode: "EA", name: "East Gwillimbury GO",
                  latitude: 44.078054, longitude: -79.455275, lines: ["BR"]),
        GOStation(stopCode: "BD", name: "Bradford GO",
                  latitude: 44.116582, longitude: -79.555298, lines: ["BR"]),
        GOStation(stopCode: "BA", name: "Barrie South GO",
                  latitude: 44.351236, longitude: -79.627286, lines: ["BR"]),
        GOStation(stopCode: "AD", name: "Allandale Waterfront GO",
                  latitude: 44.373386, longitude: -79.686421, lines: ["BR"]),

        // ── Richmond Hill ────────────────────────────────────────────────
        GOStation(stopCode: "OR", name: "Oriole GO",
                  latitude: 43.765394, longitude: -79.364575, lines: ["RH"]),
        GOStation(stopCode: "OL", name: "Old Cummer GO",
                  latitude: 43.793651, longitude: -79.371687, lines: ["RH"]),
        GOStation(stopCode: "LA", name: "Langstaff GO",
                  latitude: 43.838434, longitude: -79.423392, lines: ["RH"]),
        GOStation(stopCode: "RI", name: "Richmond Hill GO",
                  latitude: 43.874271, longitude: -79.426407, lines: ["RH"]),
        GOStation(stopCode: "GO", name: "Gormley GO",
                  latitude: 43.941613, longitude: -79.399050, lines: ["RH"]),
        GOStation(stopCode: "BM", name: "Bloomington GO",
                  latitude: 43.975950, longitude: -79.397302, lines: ["RH"]),

        // ── Stouffville ──────────────────────────────────────────────────
        GOStation(stopCode: "KE", name: "Kennedy GO",
                  latitude: 43.733026, longitude: -79.262786, lines: ["ST"]),
        GOStation(stopCode: "AG", name: "Agincourt GO",
                  latitude: 43.786134, longitude: -79.284282, lines: ["ST"]),
        GOStation(stopCode: "MK", name: "Milliken GO",
                  latitude: 43.823274, longitude: -79.301590, lines: ["ST"]),
        GOStation(stopCode: "UI", name: "Unionville GO",
                  latitude: 43.851718, longitude: -79.314746, lines: ["ST"]),
        GOStation(stopCode: "CE", name: "Centennial GO",
                  latitude: 43.873716, longitude: -79.289271, lines: ["ST"]),
        GOStation(stopCode: "MR", name: "Markham GO",
                  latitude: 43.882725, longitude: -79.262619, lines: ["ST"]),
        GOStation(stopCode: "MJ", name: "Mount Joy GO",
                  latitude: 43.900512, longitude: -79.262991, lines: ["ST"]),
        GOStation(stopCode: "ST", name: "Stouffville GO",
                  latitude: 43.970930, longitude: -79.250164, lines: ["ST"]),
        GOStation(stopCode: "LI", name: "Old Elm GO",
                  latitude: 43.990450, longitude: -79.237285, lines: ["ST"]),

        // ── Milton ───────────────────────────────────────────────────────
        GOStation(stopCode: "KP", name: "Kipling GO",
                  latitude: 43.636770, longitude: -79.535990, lines: ["MI"]),
        GOStation(stopCode: "DI", name: "Dixie GO",
                  latitude: 43.607779, longitude: -79.577460, lines: ["MI"]),
        GOStation(stopCode: "CO", name: "Cooksville GO",
                  latitude: 43.583138, longitude: -79.623960, lines: ["MI"]),
        GOStation(stopCode: "ER", name: "Erindale GO",
                  latitude: 43.567015, longitude: -79.668590, lines: ["MI"]),
        GOStation(stopCode: "SR", name: "Streetsville GO",
                  latitude: 43.575951, longitude: -79.708482, lines: ["MI"]),
        GOStation(stopCode: "ME", name: "Meadowvale GO",
                  latitude: 43.597839, longitude: -79.754182, lines: ["MI"]),
        GOStation(stopCode: "LS", name: "Lisgar GO",
                  latitude: 43.590643, longitude: -79.788287, lines: ["MI"]),
        GOStation(stopCode: "ML", name: "Milton GO",
                  latitude: 43.523696, longitude: -79.866200, lines: ["MI"]),
    ]

    /// Live catalog (Metrolinx `Stop/All` + cache), falling back to `bundled`.
    static var all: [GOStation] { StationCatalog.shared.stations }

    /// Union Station (the default / hub)
    static let union = bundled.first { $0.stopCode == "UN" }!

    /// Stations that serve a particular GO line
    static func stations(forLine code: String) -> [GOStation] {
        all.filter { $0.lines.contains(code) }
    }

    nonisolated static func station(forStopCode code: String?) -> GOStation? {
        guard let canonical = canonicalStopCode(for: code) else { return nil }
        return StationCatalog.shared.station(forCode: canonical)
            ?? bundled.first { $0.stopCode == canonical }
    }

    static func displayName(forStopCode code: String?) -> String {
        station(forStopCode: code)?.displayName ?? code ?? "Unknown Stop"
    }

    /// Human label for ServiceataGlance stop codes (often 4-letter schedule IDs like `WATE`).
    /// Prefers Stop/All cache, then catalog station names / 2-letter codes.
    static func glanceStopLabel(for rawCode: String?, apiName: String? = nil) -> String {
        if let apiName {
            let trimmed = apiName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !looksLikeInternalStopCode(trimmed) {
                return compactGlanceStationName(trimmed)
            }
        }

        guard let rawCode else { return "Unknown stop" }
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { return "Unknown stop" }

        if let cached = cachedStopName(for: code) {
            return compactGlanceStationName(cached)
        }

        if let station = station(forStopCode: code) {
            return compactGlanceStationName(station.contextMenuName)
        }

        if code.count > 2 {
            let prefix = String(code.prefix(2))
            if let station = station(forStopCode: prefix) {
                return compactGlanceStationName(station.contextMenuName)
            }
        }

        if code.count == 2 {
            return code
        }
        if let cachedPrefix = cachedStopName(for: String(code.prefix(2))) {
            return compactGlanceStationName(cachedPrefix)
        }
        return String(code.prefix(2))
    }

    static func compactGlanceStationName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Special case: shorten Brampton Innovation District to just Brampton
        if trimmed.hasPrefix("Brampton Innovation District") {
            return "Brampton"
        }
        
        if trimmed.hasSuffix(" GO") {
            return String(trimmed.dropLast(3))
        }
        return trimmed
            .replacingOccurrences(of: " Station", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func looksLikeInternalGlanceCode(_ value: String) -> Bool {
        looksLikeInternalStopCode(value)
    }

    private static func looksLikeInternalStopCode(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3, trimmed.count <= 6 else { return false }
        return trimmed.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
            && trimmed == trimmed.uppercased()
            && !trimmed.contains(" ")
    }

    static func glanceStopCodesMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return false }
        let a = lhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let b = rhs.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        if let ca = canonicalStopCode(for: a), let cb = canonicalStopCode(for: b), ca == cb {
            return true
        }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    private static func cachedStopName(for code: String) -> String? {
        struct CacheSnapshot: Codable {
            let lookup: [String: String]
            let updatedAt: Date
        }
        guard let data = SharedDefaults.userDefaults().data(forKey: SharedDefaults.stopNameDirectoryCacheKey),
              let snapshot = try? JSONDecoder().decode(CacheSnapshot.self, from: data),
              !snapshot.lookup.isEmpty else {
            return nil
        }
        return snapshot.lookup[code] ?? snapshot.lookup[code.uppercased()]
    }

    /// Find nearest station to a given CLLocation
    static func nearest(to location: CLLocation) -> GOStation {
        all.min { $0.distance(from: location) < $1.distance(from: location) } ?? union
    }

    // MARK: - Picker ordering (A–Z vs corridor)

    /// Stop codes in corridor order for a line (sequence from bundled network data).
    static func corridorStopCodes(forLine lineCode: String) -> [String] {
        var codes: [String] = []
        var seen = Set<String>()
        for station in bundled where station.lines.contains(lineCode) {
            if seen.insert(station.stopCode).inserted {
                codes.append(station.stopCode)
            }
        }
        return codes
    }

    /// Stations sorted by distance to a given location (closest first).
    static func sortedByDistance(_ stations: [GOStation], from location: CLLocation) -> [GOStation] {
        stations.sorted {
            $0.distance(from: location) < $1.distance(from: location)
        }
    }

    /// Full-network station menus (From, or To when many lines apply).
    static func sortedAlphabetically(_ stations: [GOStation]) -> [GOStation] {
        stations.sorted {
            $0.contextMenuName.localizedCaseInsensitiveCompare($1.contextMenuName) == .orderedAscending
        }
    }

    /// Line-scoped menus follow corridor order; unknown stops fall back to A–Z at the end.
    static func sortedAlongLine(_ stations: [GOStation], lineCode: String) -> [GOStation] {
        let rank = Dictionary(uniqueKeysWithValues: corridorStopCodes(forLine: lineCode).enumerated().map { ($1, $0) })
        return stations.sorted { lhs, rhs in
            let li = rank[lhs.stopCode] ?? Int.max
            let ri = rank[rhs.stopCode] ?? Int.max
            if li != ri { return li < ri }
            return lhs.contextMenuName.localizedCaseInsensitiveCompare(rhs.contextMenuName) == .orderedAscending
        }
    }

    /// All catalog stations on a line, in corridor order.
    static func stationsAlongLine(_ lineCode: String) -> [GOStation] {
        sortedAlongLine(all.filter { $0.lines.contains(lineCode) }, lineCode: lineCode)
    }
}

// MARK: - Route / line alignment

/// Keeps FROM → TO pickers and the line filter chip aligned on one corridor.
/// Auto-nearest FROM must use the same rules as a manual FROM change so a
/// leftover destination (e.g. Burlington) cannot sit on a Kitchener origin.
enum GORouteLineAlignment {
    /// Single-line stops (e.g. Brampton → Kitchener only).
    static func primaryLine(for station: GOStation) -> String? {
        station.lines.count == 1 ? station.lines.first : nil
    }

    static func sharedLines(between from: GOStation, and to: GOStation) -> Set<String> {
        Set(from.lines).intersection(Set(to.lines))
    }

    /// Rail stations on different lines connect by changing trains at Union,
    /// where every GO line meets (`RailTransferPlanner`).
    nonisolated static func connectsViaUnion(_ from: GOStation, _ to: GOStation) -> Bool {
        from.stopCode != to.stopCode
            && from.stopCode != GOStation.union.stopCode && to.stopCode != GOStation.union.stopCode
            && !from.lines.isEmpty && !to.lines.isEmpty
            && Set(from.lines).isDisjoint(with: to.lines)
    }

    /// The trip list can plan this pair: one line serves both, or a Union transfer.
    static func isPlannable(from: GOStation, to: GOStation) -> Bool {
        from.stopCode != to.stopCode && (!sharedLines(between: from, and: to).isEmpty || connectsViaUnion(from, to))
    }

    /// Line that should constrain the TO picker and trip list for the current route.
    static func effectiveLine(
        from: GOStation,
        to: GOStation,
        selectedLineCode: String?
    ) -> String? {
        if let selectedLineCode,
           from.lines.contains(selectedLineCode),
           to.lines.contains(selectedLineCode) {
            return selectedLineCode
        }
        // A destination on another line is a Union transfer; keep "All lines".
        if let primary = primaryLine(for: from), to.lines.contains(primary) {
            return primary
        }
        let shared = sharedLines(between: from, and: to)
        if shared.count == 1 {
            return shared.first
        }
        return nil
    }

    static func stationServesLine(_ station: GOStation, lineCode: String) -> Bool {
        station.lines.contains(lineCode)
    }

    /// Default destination when FROM moves onto a line the current TO doesn't serve.
    static func defaultToStation(
        forFrom from: GOStation,
        onLine lineCode: String,
        excludingFrom: Bool = true
    ) -> GOStation {
        let candidates = GOStation.stations(forLine: lineCode)
        if stationServesLine(.union, lineCode: lineCode),
           from.stopCode != GOStation.union.stopCode {
            return .union
        }
        return candidates.first { station in
            !excludingFrom || station.stopCode != from.stopCode
        } ?? .union
    }

    /// Ensures TO is valid for FROM on the given line; returns a replacement when not.
    static func normalizedToStation(
        _ to: GOStation,
        from: GOStation,
        lineCode: String
    ) -> GOStation {
        guard stationServesLine(to, lineCode: lineCode), to.stopCode != from.stopCode else {
            return defaultToStation(forFrom: from, onLine: lineCode)
        }
        return to
    }
}

// MARK: - Station Default Platforms

public enum StationTravelDirection: Sendable {
    case towardUnion
    case awayFromUnion
}

public enum StationDefaultPlatforms: Sendable {
    /// Infers travel direction (toward Union vs away from Union).
    public static func travelDirection(
        fromStop: String,
        toStop: String? = nil,
        lineCode: String? = nil,
        destination: String? = nil
    ) -> StationTravelDirection {
        let canonicalFrom = GOStation.canonicalStopCode(for: fromStop) ?? fromStop.uppercased()
        let canonicalTo = toStop.flatMap { GOStation.canonicalStopCode(for: $0) ?? $0.uppercased() }

        if let canonicalTo {
            if canonicalTo == "UN" { return .towardUnion }
            if canonicalFrom == "UN" { return .awayFromUnion }

            // If both stops are known on a line, compare their station order.
            let effectiveLine = lineCode ?? GOStation.station(forStopCode: canonicalFrom)?.lines.first
            if let effectiveLine {
                let lineStations = GOStation.stations(forLine: effectiveLine)
                if let fromIdx = lineStations.firstIndex(where: { $0.stopCode == canonicalFrom }),
                   let toIdx = lineStations.firstIndex(where: { $0.stopCode == canonicalTo }) {
                    // Union is index 0; smaller index is closer to Union
                    return toIdx < fromIdx ? .towardUnion : .awayFromUnion
                }
            }
        }

        if let destination {
            let upper = destination.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if upper == "UN" || upper.contains("UNION") {
                return .towardUnion
            }
        }

        return .awayFromUnion
    }

    /// Returns the scheduled directional platform for a station if known (e.g. `"2 · Scheduled"`).
    ///
    /// **UP Express never publishes a platform/track field** (its GTFS + GTFS-RT feeds
    /// carry schedule, delay, and vehicle position only — see `UPExpressModels.swift`),
    /// so these GO-pattern directional guesses would be fabricated for UP trips, not
    /// just unconfirmed. Bail out entirely for `lineCode == "UP"`; callers show
    /// `ProFeatureGate.noPlatformInfoBadge` instead.
    public static func defaultPlatform(
        fromStop: String,
        toStop: String? = nil,
        lineCode: String? = nil,
        destination: String? = nil
    ) -> String? {
        guard lineCode?.uppercased() != "UP" else { return nil }
        // Rail corridor defaults cannot be used as bus gate assignments.
        if let lineCode, !lineCode.isEmpty, GOLine.find(code: lineCode) == nil { return nil }

        let canonicalFrom = GOStation.canonicalStopCode(for: fromStop) ?? fromStop.uppercased()
        let direction = travelDirection(
            fromStop: canonicalFrom,
            toStop: toStop,
            lineCode: lineCode,
            destination: destination
        )

        let isTowardUnion = direction == .towardUnion

        switch canonicalFrom {
        // Kitchener Line
        case "BR": // Brampton Innovation District
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "MO": // Mount Pleasant
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "MA": // Malton
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "ET": // Etobicoke North
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "WE": // Weston (GO only — UP Express has no platform data, guarded above)
            return isTowardUnion ? "2 · Scheduled" : "3 · Scheduled"
        case "BL": // Bloor
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"

        // Lakeshore West
        case "EX": // Exhibition (Track 1 is North track into Union)
            return isTowardUnion ? "1 · Scheduled" : "2 · Scheduled"
        case "MI": // Mimico
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "LO": // Long Branch
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "PO": // Port Credit
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "CL": // Clarkson
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "OA": // Oakville
            return isTowardUnion ? "2 · Scheduled" : "3 · Scheduled"
        case "BO": // Bronte
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "AP": // Appleby
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "BU": // Burlington
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"
        case "AL": // Aldershot
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"

        // Lakeshore East
        case "DA", "SC", "EG", "GU", "RO", "PIN", "AJ", "WH":
            return isTowardUnion ? "1 · Scheduled" : "2 · Scheduled"

        // Barrie Line
        case "DW", "RU", "MP", "KC", "AU":
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"

        // Milton Line
        case "DI", "CO", "SR", "ME", "LS":
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"

        // Stouffville Line
        case "UI", "CE", "ST":
            return isTowardUnion ? "2 · Scheduled" : "1 · Scheduled"

        // UP Express
        case "PA":
            return "1 · Scheduled"

        // Major Bus Terminals
        case "00019", "019", "19", "YRKDLT": // Yorkdale Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "36": return "5 · Scheduled"
            case "19": return "2 · Scheduled"
            case "27": return "1 · Scheduled"
            case "33": return "4 · Scheduled"
            case "92", "94": return "3 · Scheduled"
            default: return "5 · Scheduled"
            }

        case "00225", "225", "08032", "8032": // Bramalea Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "36": return "10 · Scheduled"
            case "30": return "8 · Scheduled"
            case "31": return "9 · Scheduled"
            case "41": return "12 · Scheduled"
            case "47", "48": return "14 · Scheduled"
            default: return "10 · Scheduled"
            }

        case "02300", "2300", "UNIONT": // Union Station Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "16": return "3 · Scheduled"
            case "18": return "2 · Scheduled"
            case "21": return "4 · Scheduled"
            case "31": return "5 · Scheduled"
            case "65": return "6 · Scheduled"
            case "71": return "7 · Scheduled"
            default: return "3 · Scheduled"
            }

        case "00132", "132", "00133", "133": // Square One Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "19": return "1 · Scheduled"
            case "21": return "4 · Scheduled"
            case "29": return "7 · Scheduled"
            case "40": return "8 · Scheduled"
            case "41": return "5 · Scheduled"
            case "47": return "3 · Scheduled"
            case "56": return "6 · Scheduled"
            case "94": return "2 · Scheduled"
            default: return "1 · Scheduled"
            }

        case "00013", "013", "13": // Finch Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "19": return "8 · Scheduled"
            case "27": return "7 · Scheduled"
            case "32": return "6 · Scheduled"
            case "67": return "5 · Scheduled"
            case "96": return "4 · Scheduled"
            default: return "8 · Scheduled"
            }

        case "00011", "011", "11": // York Mills Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "33": return "1 · Scheduled"
            case "36": return "2 · Scheduled"
            case "96": return "3 · Scheduled"
            default: return "2 · Scheduled"
            }

        case "02778", "2778": // Kipling Bus Terminal
            return "1 · Scheduled"

        case "02673", "2673", "02674", "2674": // Hwy 407 Bus Terminal
            let digits = lineCode.flatMap { String($0.prefix(while: { $0.isNumber })) } ?? ""
            switch digits {
            case "40": return "4 · Scheduled"
            case "41": return "5 · Scheduled"
            case "47": return "3 · Scheduled"
            case "48": return "2 · Scheduled"
            case "52": return "6 · Scheduled"
            case "54": return "7 · Scheduled"
            default: return "3 · Scheduled"
            }

        default:
            return nil
        }
    }
}

// MARK: - Official GTFS Rail Track Shapes & Corridor Geometry

/// Provides Metrolinx GTFS rail track polylines (`go-rail-shapes.json`) so map overlays and
/// trip corridors follow physical railway tracks on land instead of straight chords across water,
/// and splits a single corridor polyline cleanly at the live train or last passed stop.
nonisolated enum GORailTrackShapes: Sendable {
    struct PolylineSplitResult: Sendable {
        let passed: [CLLocationCoordinate2D]
        let upcoming: [CLLocationCoordinate2D]
        let splitPoint: CLLocationCoordinate2D
        let perpendicularDistanceMeters: CLLocationDistance
        let distanceAlongMeters: CLLocationDistance
        let totalLengthMeters: CLLocationDistance

        var progressFraction: Double {
            guard totalLengthMeters > 0 else { return 0 }
            return min(1, max(0, distanceAlongMeters / totalLengthMeters))
        }
    }

    private struct ShapeFilePayload: Decodable {
        let version: Int
        let shapes: [String: ShapeRecord]
    }

    private struct ShapeRecord: Decodable, Sendable {
        let id: String
        let stationOrder: [String]
        let stationIndices: [String: Int]
        let coordinates: [[Double]]

        var clCoordinates: [CLLocationCoordinate2D] {
            coordinates.compactMap { pair in
                guard pair.count >= 2 else { return nil }
                let coord = CLLocationCoordinate2D(latitude: pair[0], longitude: pair[1])
                return CLLocationCoordinate2DIsValid(coord) ? coord : nil
            }
        }
    }

    private static let shapesByID: [String: ShapeRecord] = {
        guard let url = Bundle.main.url(forResource: "go-rail-shapes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ShapeFilePayload.self, from: data) else {
            return [:]
        }
        return decoded.shapes
    }()

    private static let primaryShapeIDByLine: [String: String] = [
        "LW": "UNNI",
        "LE": "UNOS",
        "KI": "UNSF",
        "BR": "UNAD",
        "RH": "UNBM",
        "ST": "UNLI",
        "MI": "UNML",
        "UP": "UNPA"
    ]

    /// Full-line track polylines for a rail line code (`LW` returns main Niagara track + `AL -> HA` spur).
    static func linePolylines(forLine lineCode: String) -> [[CLLocationCoordinate2D]] {
        let code = lineCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if code == "LW" {
            var polylines: [[CLLocationCoordinate2D]] = []
            if let unni = shapesByID["UNNI"]?.clCoordinates, unni.count >= 2 {
                polylines.append(unni)
            }
            if let unha = shapesByID["UNHA"],
               let alIdx = unha.stationIndices["AL"],
               let haIdx = unha.stationIndices["HA"],
               alIdx < haIdx {
                let coords = unha.clCoordinates
                if haIdx < coords.count {
                    polylines.append(Array(coords[alIdx...haIdx]))
                }
            }
            if !polylines.isEmpty { return polylines }
        } else if let shapeID = primaryShapeIDByLine[code],
                  let coords = shapesByID[shapeID]?.clCoordinates,
                  coords.count >= 2 {
            return [coords]
        }

        let fallback = GOStation.stationsAlongLine(code).compactMap { station -> CLLocationCoordinate2D? in
            guard station.hasCoordinates else { return nil }
            let c = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
            return CLLocationCoordinate2DIsValid(c) ? c : nil
        }
        return fallback.count >= 2 ? [fallback] : []
    }

    /// Primary end-to-end track polyline for a rail line code.
    static func primaryLineCoordinates(forLine lineCode: String) -> [CLLocationCoordinate2D] {
        linePolylines(forLine: lineCode).first ?? []
    }

    /// Slices the exact GTFS rail track polyline between `fromCode` and `toCode` in travel order (`from -> to`).
    static func corridorCoordinates(
        lineCode: String?,
        fromCode: String,
        toCode: String,
        fallback: [CLLocationCoordinate2D] = []
    ) -> [CLLocationCoordinate2D] {
        let canonicalFrom = GOStation.canonicalStopCode(for: fromCode)?.uppercased()
            ?? fromCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let canonicalTo = GOStation.canonicalStopCode(for: toCode)?.uppercased()
            ?? toCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()

        guard !canonicalFrom.isEmpty, !canonicalTo.isEmpty, canonicalFrom != canonicalTo else {
            return fallback
        }

        let normalizedLine = lineCode?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        var candidateShapeIDs: [String] = []
        if normalizedLine == "LW" {
            if canonicalFrom == "HA" || canonicalTo == "HA" {
                candidateShapeIDs.append("UNHA")
            }
            candidateShapeIDs.append("UNNI")
            if !candidateShapeIDs.contains("UNHA") {
                candidateShapeIDs.append("UNHA")
            }
        } else if let normalizedLine, let primary = primaryShapeIDByLine[normalizedLine] {
            candidateShapeIDs.append(primary)
        }
        for sid in ["UNNI", "UNHA", "UNOS", "UNSF", "UNAD", "UNBM", "UNLI", "UNML", "UNPA"]
        where !candidateShapeIDs.contains(sid) {
            candidateShapeIDs.append(sid)
        }

        for sid in candidateShapeIDs {
            guard let shape = shapesByID[sid],
                  let fromIdx = shape.stationIndices[canonicalFrom],
                  let toIdx = shape.stationIndices[canonicalTo],
                  fromIdx != toIdx else {
                continue
            }
            let coords = shape.clCoordinates
            let lo = min(fromIdx, toIdx)
            let hi = max(fromIdx, toIdx)
            guard lo >= 0, hi < coords.count else { continue }
            let slice = Array(coords[lo...hi])
            return fromIdx <= toIdx ? slice : Array(slice.reversed())
        }

        // Fallback to ordered stations along a shared rail line if shape JSON is absent.
        if let line = normalizedLine ?? GOStation.station(forStopCode: canonicalFrom)?.lines.first {
            let stations = GOStation.stationsAlongLine(line)
            if let fromIdx = stations.firstIndex(where: { $0.stopCode == canonicalFrom }),
               let toIdx = stations.firstIndex(where: { $0.stopCode == canonicalTo }),
               fromIdx != toIdx {
                let lo = min(fromIdx, toIdx)
                let hi = max(fromIdx, toIdx)
                let slice = Array(stations[lo...hi])
                let ordered = fromIdx <= toIdx ? slice : Array(slice.reversed())
                let coords = ordered.compactMap { stn -> CLLocationCoordinate2D? in
                    guard stn.hasCoordinates else { return nil }
                    return CLLocationCoordinate2D(latitude: stn.latitude, longitude: stn.longitude)
                }
                if coords.count >= 2 { return coords }
            }
        }

        return fallback
    }

    /// Projects `target` onto `coordinates` and splits the single polyline into `(passed, upcoming)`
    /// meeting at the exact same `splitPoint` with zero gap.
    static func splitPolyline(
        _ coordinates: [CLLocationCoordinate2D],
        at target: CLLocationCoordinate2D
    ) -> PolylineSplitResult? {
        guard coordinates.count >= 2, CLLocationCoordinate2DIsValid(target) else { return nil }

        let cosLat = max(0.2, cos(target.latitude * .pi / 180.0))
        var cumulativeLengths: [CLLocationDistance] = [0]
        cumulativeLengths.reserveCapacity(coordinates.count)

        for i in 0..<(coordinates.count - 1) {
            let segLen = distanceMeters(coordinates[i], coordinates[i + 1])
            cumulativeLengths.append((cumulativeLengths.last ?? 0) + segLen)
        }
        let totalLength = cumulativeLengths.last ?? 0

        var bestSegIndex = 0
        var bestT = 0.0
        var bestPoint = coordinates[0]
        var bestPerpDist = CLLocationDistance.greatestFiniteMagnitude

        let px = target.longitude * cosLat
        let py = target.latitude

        for i in 0..<(coordinates.count - 1) {
            let a = coordinates[i]
            let b = coordinates[i + 1]
            let ax = a.longitude * cosLat
            let ay = a.latitude
            let bx = b.longitude * cosLat
            let by = b.latitude
            let dx = bx - ax
            let dy = by - ay
            let denom = dx * dx + dy * dy
            let t: Double
            if denom <= 1e-16 {
                t = 0
            } else {
                t = min(1.0, max(0.0, ((px - ax) * dx + (py - ay) * dy) / denom))
            }
            let proj = CLLocationCoordinate2D(
                latitude: a.latitude + t * (b.latitude - a.latitude),
                longitude: a.longitude + t * (b.longitude - a.longitude)
            )
            let d = distanceMeters(target, proj)
            if d < bestPerpDist {
                bestPerpDist = d
                bestSegIndex = i
                bestT = t
                bestPoint = proj
            }
        }

        let segLength = distanceMeters(coordinates[bestSegIndex], coordinates[bestSegIndex + 1])
        let distanceAlong = cumulativeLengths[bestSegIndex] + bestT * segLength

        var passed = Array(coordinates[0...bestSegIndex])
        if let last = passed.last, distanceMeters(last, bestPoint) > 0.5 {
            passed.append(bestPoint)
        } else if !passed.isEmpty {
            passed[passed.count - 1] = bestPoint
        }

        var upcoming: [CLLocationCoordinate2D] = [bestPoint]
        let remaining = coordinates[(bestSegIndex + 1)...]
        for pt in remaining {
            if let last = upcoming.last, distanceMeters(last, pt) <= 0.5 {
                continue
            }
            upcoming.append(pt)
        }

        return PolylineSplitResult(
            passed: passed.count >= 2 ? passed : [],
            upcoming: upcoming.count >= 2 ? upcoming : [],
            splitPoint: bestPoint,
            perpendicularDistanceMeters: bestPerpDist,
            distanceAlongMeters: distanceAlong,
            totalLengthMeters: totalLength
        )
    }

    static func distanceMeters(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}
