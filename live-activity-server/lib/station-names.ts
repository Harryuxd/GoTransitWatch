// Passenger station names from GOStations.swift bundled catalogue.
export const STATION_NAMES: Record<string, string> = {
  "UN": "Union Station",
  "EX": "Exhibition",
  "MI": "Mimico",
  "LO": "Long Branch",
  "PO": "Port Credit",
  "CL": "Clarkson",
  "OA": "Oakville",
  "BO": "Bronte",
  "AP": "Appleby",
  "BU": "Burlington",
  "AL": "Aldershot",
  "HA": "Hamilton GO Centre",
  "WR": "West Harbour",
  "CF": "Confederation",
  "SCTH": "St. Catharines",
  "NI": "Niagara Falls",
  "DA": "Danforth",
  "SC": "Scarborough",
  "EG": "Eglinton",
  "GU": "Guildwood",
  "RO": "Rouge Hill",
  "PIN": "Pickering",
  "AJ": "Ajax",
  "WH": "Whitby",
  "OS": "Durham College Oshawa",
  "BL": "Bloor",
  "MD": "Mount Dennis",
  "WE": "Weston",
  "ET": "Etobicoke North",
  "MA": "Malton",
  "BE": "Bramalea",
  "BR": "Brampton Innovation District",
  "MO": "Mount Pleasant",
  "GE": "Georgetown",
  "AC": "Acton",
  "GL": "Guelph Central",
  "KI": "Kitchener",
  "SF": "Stratford",
  "DW": "Downsview Park",
  "RU": "Rutherford",
  "MP": "Maple",
  "KC": "King City",
  "AU": "Aurora",
  "NE": "Newmarket",
  "EA": "East Gwillimbury",
  "BA": "Barrie South",
  "AD": "Allandale Waterfront",
  "OL": "Old Cummer",
  "LA": "Langstaff",
  "RI": "Richmond Hill",
  "GO": "Gormley",
  "BM": "Bloomington",
  "KE": "Kennedy",
  "AG": "Agincourt",
  "MK": "Milliken",
  "UI": "Unionville",
  "CE": "Centennial",
  "ST": "Stouffville",
  "LI": "Old Elm",
  "KP": "Kipling",
  "DI": "Dixie",
  "CO": "Cooksville",
  "ER": "Erindale",
  "SR": "Streetsville",
  "ME": "Meadowvale",
  "LS": "Lisgar",
  "ML": "Milton",
  "BD": "Bradford",
  "OR": "Oriole",
  "MR": "Markham",
  "MJ": "Mount Joy"
};

/**
 * Short passenger names for notification labels ("[Union]"), only where the
 * catalogue name is long or carries a suffix. Mirrored in the app's
 * `AlertScopeStationNames.shortNameOverrides` (ServiceAlert+ScopeLabel.swift); both are checked against
 * `Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json`.
 */
export const STATION_SHORT_NAMES: Record<string, string> = {
  "UN": "Union",
  "OS": "Oshawa",
  "HA": "Hamilton",
  "BR": "Brampton",
  "GL": "Guelph",
};

/** Short name for a GO station code, or undefined when the code is not a GO station. */
export function shortStationName(code: string): string | undefined {
  const key = code.trim().toUpperCase();
  const override = STATION_SHORT_NAMES[key];
  if (override) return override;
  const name = STATION_NAMES[key];
  return name?.replace(/\s+(GO|Station)$/i, "").trim();
}
