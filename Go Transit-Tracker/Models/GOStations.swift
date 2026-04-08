import Foundation
import CoreLocation

// MARK: - GO Station
/// A named GO Transit station with coordinates and the line(s) that serve it.
struct GOStation: Identifiable, Hashable {
    let id       = UUID()
    let stopCode : String
    let name     : String
    let latitude : Double
    let longitude: Double
    let lines    : [String]     // GO line codes that stop here

    var displayName: String { name }

    // Distance from a given CLLocation (metres)
    func distance(from location: CLLocation) -> CLLocationDistance {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: location)
    }

    // Human-readable distance string
    func distanceString(from location: CLLocation?) -> String? {
        guard let location else { return nil }
        let km = distance(from: location) / 1_000
        return km < 1
            ? String(format: "%.0f m",  km * 1_000)
            : String(format: "%.1f km", km)
    }

    static func == (lhs: GOStation, rhs: GOStation) -> Bool { lhs.stopCode == rhs.stopCode }
    func hash(into hasher: inout Hasher) { hasher.combine(stopCode) }
}

// MARK: - Full Station List
extension GOStation {
    private static func canonicalStopCode(for rawCode: String?) -> String? {
        guard let rawCode else { return nil }
        switch rawCode.uppercased() {
        case "BR": return "BP"   // schedule alias for Brampton Innovation District GO
        case "BE": return "BR2"  // schedule alias for Bramalea GO
        case "WE": return "WN"   // schedule alias for Weston GO
        default: return rawCode
        }
    }

    /// All GO Transit rail stations ordered geographically per line
    static let all: [GOStation] = [

        // ── Hub ──────────────────────────────────────────────────────────
        GOStation(stopCode: "UN", name: "Union Station",
                  latitude: 43.6452, longitude: -79.3806,
                  lines: ["LW","LE","KI","BR","RH","ST","MI"]),

        // ── Lakeshore West ───────────────────────────────────────────────
        GOStation(stopCode: "EX", name: "Exhibition",
                  latitude: 43.6357, longitude: -79.4193, lines: ["LW"]),
        GOStation(stopCode: "MM", name: "Mimico",
                  latitude: 43.6124, longitude: -79.5051, lines: ["LW"]),
        GOStation(stopCode: "LB", name: "Long Branch",
                  latitude: 43.5951, longitude: -79.5420, lines: ["LW"]),
        GOStation(stopCode: "PC", name: "Port Credit",
                  latitude: 43.5520, longitude: -79.5833, lines: ["LW"]),
        GOStation(stopCode: "CL", name: "Clarkson",
                  latitude: 43.5178, longitude: -79.6218, lines: ["LW"]),
        GOStation(stopCode: "OA", name: "Oakville",
                  latitude: 43.4499, longitude: -79.6789, lines: ["LW"]),
        GOStation(stopCode: "BO", name: "Bronte",
                  latitude: 43.4037, longitude: -79.7314, lines: ["LW"]),
        GOStation(stopCode: "AP", name: "Appleby",
                  latitude: 43.3889, longitude: -79.7618, lines: ["LW"]),
        GOStation(stopCode: "BU", name: "Burlington",
                  latitude: 43.3498, longitude: -79.7994, lines: ["LW"]),
        GOStation(stopCode: "AL", name: "Aldershot",
                  latitude: 43.3280, longitude: -79.8608, lines: ["LW"]),

        // ── Lakeshore East ───────────────────────────────────────────────
        GOStation(stopCode: "DA", name: "Danforth",
                  latitude: 43.6859, longitude: -79.3235, lines: ["LE"]),
        GOStation(stopCode: "SC", name: "Scarborough",
                  latitude: 43.7230, longitude: -79.2489, lines: ["LE"]),
        GOStation(stopCode: "EL", name: "Eglinton",
                  latitude: 43.7361, longitude: -79.2142, lines: ["LE"]),
        GOStation(stopCode: "GU", name: "Guildwood",
                  latitude: 43.7456, longitude: -79.1892, lines: ["LE"]),
        GOStation(stopCode: "RO", name: "Rouge Hill",
                  latitude: 43.8028, longitude: -79.1353, lines: ["LE"]),
        GOStation(stopCode: "PI", name: "Pickering",
                  latitude: 43.8337, longitude: -79.0793, lines: ["LE"]),
        GOStation(stopCode: "AJ", name: "Ajax",
                  latitude: 43.8418, longitude: -79.0159, lines: ["LE"]),
        GOStation(stopCode: "WH", name: "Whitby",
                  latitude: 43.8671, longitude: -78.9420, lines: ["LE"]),
        GOStation(stopCode: "OS", name: "Oshawa",
                  latitude: 43.8924, longitude: -78.8547, lines: ["LE"]),

        // ── Kitchener ────────────────────────────────────────────────────
        GOStation(stopCode: "BL", name: "Bloor GO",
                  latitude: 43.6596, longitude: -79.4523, lines: ["KI"]),
        GOStation(stopCode: "MD", name: "Mount Dennis GO",
                  latitude: 43.6908, longitude: -79.4876, lines: ["KI"]),
        GOStation(stopCode: "WN", name: "Weston GO",
                  latitude: 43.7023, longitude: -79.5168, lines: ["KI"]),
        GOStation(stopCode: "ET", name: "Etobicoke North GO",
                  latitude: 43.7249, longitude: -79.5619, lines: ["KI"]),
        GOStation(stopCode: "MA", name: "Malton GO",
                  latitude: 43.7234, longitude: -79.6475, lines: ["KI"]),
        GOStation(stopCode: "BR2", name: "Bramalea GO",
                  latitude: 43.7050, longitude: -79.7143, lines: ["KI"]),
        GOStation(stopCode: "BP", name: "Brampton Innovation District GO",
                  latitude: 43.6834, longitude: -79.7651, lines: ["KI"]),
        GOStation(stopCode: "MP", name: "Mount Pleasant GO",
                  latitude: 43.6607, longitude: -79.8403, lines: ["KI"]),
        GOStation(stopCode: "GT", name: "Georgetown GO",
                  latitude: 43.6524, longitude: -79.9235, lines: ["KI"]),
        GOStation(stopCode: "AC", name: "Acton GO",
                  latitude: 43.6308, longitude: -80.0457, lines: ["KI"]),
        GOStation(stopCode: "GL", name: "Guelph Central GO",
                  latitude: 43.5449, longitude: -80.2456, lines: ["KI"]),
        GOStation(stopCode: "KI", name: "Kitchener GO",
                  latitude: 43.4516, longitude: -80.4990, lines: ["KI"]),

        // ── Barrie ───────────────────────────────────────────────────────
        GOStation(stopCode: "DP", name: "Downsview Park",
                  latitude: 43.7497, longitude: -79.4742, lines: ["BR"]),
        GOStation(stopCode: "RU", name: "Rutherford",
                  latitude: 43.8097, longitude: -79.5305, lines: ["BR"]),
        GOStation(stopCode: "ML", name: "Maple",
                  latitude: 43.8468, longitude: -79.5305, lines: ["BR"]),
        GOStation(stopCode: "KC", name: "King City",
                  latitude: 43.9235, longitude: -79.5345, lines: ["BR"]),
        GOStation(stopCode: "AU", name: "Aurora",
                  latitude: 44.0105, longitude: -79.4564, lines: ["BR"]),
        GOStation(stopCode: "NE", name: "Newmarket",
                  latitude: 44.0540, longitude: -79.4567, lines: ["BR"]),
        GOStation(stopCode: "EW", name: "East Gwillimbury",
                  latitude: 44.1079, longitude: -79.4406, lines: ["BR"]),
        GOStation(stopCode: "BS", name: "Barrie South",
                  latitude: 44.3406, longitude: -79.7025, lines: ["BR"]),
        GOStation(stopCode: "BA", name: "Barrie",
                  latitude: 44.3894, longitude: -79.6903, lines: ["BR"]),

        // ── Richmond Hill ────────────────────────────────────────────────
        GOStation(stopCode: "OC", name: "Old Cummer",
                  latitude: 43.7681, longitude: -79.3824, lines: ["RH"]),
        GOStation(stopCode: "LS", name: "Langstaff",
                  latitude: 43.8181, longitude: -79.4037, lines: ["RH"]),
        GOStation(stopCode: "RI", name: "Richmond Hill",
                  latitude: 43.8709, longitude: -79.4434, lines: ["RH"]),
        GOStation(stopCode: "GY", name: "Gormley",
                  latitude: 43.9523, longitude: -79.3833, lines: ["RH"]),

        // ── Stouffville ──────────────────────────────────────────────────
        GOStation(stopCode: "KN", name: "Kennedy",
                  latitude: 43.7381, longitude: -79.2629, lines: ["ST"]),
        GOStation(stopCode: "AG", name: "Agincourt",
                  latitude: 43.7827, longitude: -79.2679, lines: ["ST"]),
        GOStation(stopCode: "MK", name: "Milliken",
                  latitude: 43.8182, longitude: -79.2705, lines: ["ST"]),
        GOStation(stopCode: "UV", name: "Unionville",
                  latitude: 43.8567, longitude: -79.3156, lines: ["ST"]),
        GOStation(stopCode: "CN", name: "Centennial",
                  latitude: 43.8872, longitude: -79.2812, lines: ["ST"]),
        GOStation(stopCode: "SV", name: "Stouffville",
                  latitude: 43.9699, longitude: -79.2496, lines: ["ST"]),
        GOStation(stopCode: "LV", name: "Lincolnville",
                  latitude: 44.0302, longitude: -79.2270, lines: ["ST"]),

        // ── Milton ───────────────────────────────────────────────────────
        GOStation(stopCode: "KP", name: "Kipling",
                  latitude: 43.6364, longitude: -79.5366, lines: ["MI"]),
        GOStation(stopCode: "DX", name: "Dixie",
                  latitude: 43.6091, longitude: -79.5926, lines: ["MI"]),
        GOStation(stopCode: "CV", name: "Cooksville",
                  latitude: 43.5842, longitude: -79.6187, lines: ["MI"]),
        GOStation(stopCode: "ER", name: "Erindale",
                  latitude: 43.5556, longitude: -79.6633, lines: ["MI"]),
        GOStation(stopCode: "SS", name: "Streetsville",
                  latitude: 43.5839, longitude: -79.7156, lines: ["MI"]),
        GOStation(stopCode: "MW", name: "Meadowvale",
                  latitude: 43.5879, longitude: -79.7567, lines: ["MI"]),
        GOStation(stopCode: "LG", name: "Lisgar",
                  latitude: 43.5845, longitude: -79.7889, lines: ["MI"]),
        GOStation(stopCode: "MT", name: "Milton",
                  latitude: 43.5191, longitude: -79.8825, lines: ["MI"]),
    ]

    /// Union Station (the default / hub)
    static let union = all.first { $0.stopCode == "UN" }!

    /// Stations that serve a particular GO line
    static func stations(forLine code: String) -> [GOStation] {
        all.filter { $0.lines.contains(code) }
    }

    static func station(forStopCode code: String?) -> GOStation? {
        guard let canonical = canonicalStopCode(for: code) else { return nil }
        return all.first { $0.stopCode == canonical }
    }

    static func displayName(forStopCode code: String?) -> String {
        station(forStopCode: code)?.displayName ?? code ?? "Unknown Stop"
    }

    /// Find nearest station to a given CLLocation
    static func nearest(to location: CLLocation) -> GOStation {
        all.min { $0.distance(from: location) < $1.distance(from: location) } ?? union
    }
}
