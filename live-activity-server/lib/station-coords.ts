/**
 * GO rail station coordinates — generated from Go Transit-Tracker/Models/GOStations.swift.
 * Re-run the Python extractor in trip-updater docs if stations change.
 */

export const GO_STATION_COORDS: Record<string, { lat: number; lon: number }> = {
  UN: { lat: 43.6452, lon: -79.3806 },
  EX: { lat: 43.6357, lon: -79.4193 },
  MI: { lat: 43.6124, lon: -79.5051 },
  LO: { lat: 43.5951, lon: -79.5420 },
  PO: { lat: 43.5520, lon: -79.5833 },
  CL: { lat: 43.5178, lon: -79.6218 },
  OA: { lat: 43.4499, lon: -79.6789 },
  BO: { lat: 43.4037, lon: -79.7314 },
  AP: { lat: 43.3889, lon: -79.7618 },
  BU: { lat: 43.3498, lon: -79.7994 },
  AL: { lat: 43.3280, lon: -79.8608 },
  HA: { lat: 43.2528, lon: -79.8672 },
  WR: { lat: 43.2669, lon: -79.8663 },
  CF: { lat: 43.2425, lon: -79.7660 },
  SCTH: { lat: 43.1497, lon: -79.2608 },
  NI: { lat: 43.1089, lon: -79.0636 },
  DA: { lat: 43.6859, lon: -79.3235 },
  SC: { lat: 43.7230, lon: -79.2489 },
  EG: { lat: 43.7361, lon: -79.2142 },
  GU: { lat: 43.7456, lon: -79.1892 },
  RO: { lat: 43.8028, lon: -79.1353 },
  PIN: { lat: 43.8337, lon: -79.0793 },
  AJ: { lat: 43.8418, lon: -79.0159 },
  WH: { lat: 43.8671, lon: -78.9420 },
  OS: { lat: 43.8924, lon: -78.8547 },
  BL: { lat: 43.6596, lon: -79.4523 },
  MD: { lat: 43.6908, lon: -79.4876 },
  WE: { lat: 43.7023, lon: -79.5168 },
  ET: { lat: 43.7249, lon: -79.5619 },
  MA: { lat: 43.7234, lon: -79.6475 },
  BE: { lat: 43.7050, lon: -79.7143 },
  BR: { lat: 43.6834, lon: -79.7651 },
  MO: { lat: 43.6607, lon: -79.8403 },
  GE: { lat: 43.6524, lon: -79.9235 },
  AC: { lat: 43.6308, lon: -80.0457 },
  GL: { lat: 43.5449, lon: -80.2456 },
  KI: { lat: 43.4516, lon: -80.4990 },
  SF: { lat: 43.3700, lon: -80.9820 },
  DW: { lat: 43.7497, lon: -79.4742 },
  RU: { lat: 43.8097, lon: -79.5305 },
  MP: { lat: 43.8468, lon: -79.5305 },
  KC: { lat: 43.9235, lon: -79.5345 },
  AU: { lat: 44.0105, lon: -79.4564 },
  NE: { lat: 44.0540, lon: -79.4567 },
  EA: { lat: 44.1079, lon: -79.4406 },
  BA: { lat: 44.3406, lon: -79.7025 },
  AD: { lat: 44.3894, lon: -79.6903 },
  OL: { lat: 43.7681, lon: -79.3824 },
  LA: { lat: 43.8181, lon: -79.4037 },
  RI: { lat: 43.8709, lon: -79.4434 },
  GO: { lat: 43.9523, lon: -79.3833 },
  BM: { lat: 43.9756, lon: -79.3980 },
  KE: { lat: 43.7381, lon: -79.2629 },
  AG: { lat: 43.7827, lon: -79.2679 },
  MK: { lat: 43.8182, lon: -79.2705 },
  UI: { lat: 43.8567, lon: -79.3156 },
  CE: { lat: 43.8872, lon: -79.2812 },
  ST: { lat: 43.9699, lon: -79.2496 },
  LI: { lat: 44.0302, lon: -79.2270 },
  KP: { lat: 43.6364, lon: -79.5366 },
  DI: { lat: 43.6091, lon: -79.5926 },
  CO: { lat: 43.5842, lon: -79.6187 },
  ER: { lat: 43.5556, lon: -79.6633 },
  SR: { lat: 43.5839, lon: -79.7156 },
  ME: { lat: 43.5879, lon: -79.7567 },
  LS: { lat: 43.5845, lon: -79.7889 },
  ML: { lat: 43.5191, lon: -79.8825 },
};

const EARTH_RADIUS_KM = 6371;

function haversineKm(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS_KM * Math.asin(Math.sqrt(a));
}

export function trainDistanceToOriginKm(
  trainLat: number | null | undefined,
  trainLon: number | null | undefined,
  fromCode: string
): number | null {
  if (trainLat == null || trainLon == null) return null;
  if (Math.abs(trainLat) < 0.01 || Math.abs(trainLon) < 0.01) return null;
  const station = GO_STATION_COORDS[fromCode.trim().toUpperCase()];
  if (!station) return null;
  return Math.max(0, haversineKm(trainLat, trainLon, station.lat, station.lon));
}

/** Straight-line distance between two stations; null when either is unknown. */
export function stationDistanceKm(fromCode: string, toCode: string): number | null {
  const a = GO_STATION_COORDS[fromCode.trim().toUpperCase()];
  const b = GO_STATION_COORDS[toCode.trim().toUpperCase()];
  return a && b ? haversineKm(a.lat, a.lon, b.lat, b.lon) : null;
}
