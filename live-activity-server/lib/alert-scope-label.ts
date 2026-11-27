import { msg, type SupportedLocale } from "./i18n/index.js";
import { STATION_NAMES, shortStationName } from "./station-names.js";

/**
 * Scope label for favourite service-alert notifications ("[Danforth] Elevator closures").
 * Mirrors `ServiceAlert+ScopeLabel.swift`; both run the cases in
 * `Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json`.
 *
 * The label shows what the alert covers (its stops, else its tagged line, else its
 * route). Favourites only decide which station or line is named first.
 */

const LINE_NAMES: Record<string, string> = {
  LW: "Lakeshore West", LE: "Lakeshore East", KI: "Kitchener", MI: "Milton",
  BR: "Barrie", RH: "Richmond Hill", ST: "Stouffville", UP: "UP Express",
};

export interface ScopeAlertInput {
  title: string;
  /** Listed stop codes in GO's order (stations or bus stops). */
  stationCodes: string[];
  /** Train lines from GO's own tags, in feed order. */
  taggedLineCodes?: string[];
  /** Bus route codes from GO's own tags, in feed order. */
  routeCodes?: string[];
}

export interface ScopeFavourites {
  lineCodes: string[];
  /** In the rider's own order. */
  stationCodes: string[];
}

export type AlertScope =
  | { kind: "station"; code: string; name: string; more: number }
  | { kind: "line"; code: string; name: string; more: 0 }
  | { kind: "route"; code: string; more: number };

const upper = (codes: string[] | undefined) => (codes ?? []).map(c => c.trim().toUpperCase()).filter(Boolean);
const lineKey = (code: string) => (code === "GT" ? "KI" : code);

/** What the alert covers, independent of language. Null when nothing usable is listed. */
export function alertScope(alert: ScopeAlertInput, favourites: ScopeFavourites): AlertScope | null {
  const stops = upper(alert.stationCodes);
  const stations = stops.filter(code => shortStationName(code) !== undefined);
  if (stations.length) {
    const followed = upper(favourites.stationCodes).find(code => stations.includes(code));
    const lead = followed ?? stations[0];
    return { kind: "station", code: lead, name: shortStationName(lead)!, more: stops.length - 1 };
  }
  const tagged = upper(alert.taggedLineCodes).map(lineKey).filter(code => code in LINE_NAMES);
  if (tagged.length) {
    const followedLines = new Set(upper(favourites.lineCodes).map(lineKey));
    const lead = tagged.find(code => followedLines.has(code)) ?? tagged[0];
    return { kind: "line", code: lead, name: LINE_NAMES[lead], more: 0 };
  }
  const routes = upper(alert.routeCodes);
  if (routes.length) return { kind: "route", code: routes[0], more: routes.length - 1 };
  return null;
}

/** Localized bracket text, e.g. "[Danforth +4]" or "[Route 41 +1]". */
export function formatScopeLabel(scope: AlertScope, locale: SupportedLocale | undefined): string {
  const name = scope.kind === "route" ? msg("alert_label.route", locale, { route: scope.code }) : scope.name;
  return scope.more > 0
    ? msg("alert_label.more", locale, { name, count: scope.more })
    : msg("alert_label.single", locale, { name });
}

const normalize = (value: string) => value.toLowerCase().replace(/\s+/gu, " ");
const stripSuffix = (value: string) => value.replace(/\s+(GO|Station)$/i, "").trim();

/** True when GO's own title already names the place the label would show. */
export function titleNamesScope(title: string, scope: AlertScope): boolean {
  const haystack = normalize(title);
  const needles: string[] = [];
  if (scope.kind === "station") {
    needles.push(scope.name);
    const catalogue = STATION_NAMES[scope.code];
    if (catalogue) needles.push(stripSuffix(catalogue));
  } else if (scope.kind === "line") {
    needles.push(scope.name);
  } else {
    needles.push(`route ${scope.code}`);
  }
  return needles.some(needle => needle && haystack.includes(normalize(needle)));
}

/** Title for a single alert: "[Label] GO title", or GO's title unchanged. */
export function labelledAlertTitle(
  alert: ScopeAlertInput,
  favourites: ScopeFavourites,
  locale: SupportedLocale | undefined,
  title: string = alert.title,
): string {
  const trimmed = title.trim();
  const scope = alertScope(alert, favourites);
  if (!scope || titleNamesScope(trimmed, scope)) return trimmed;
  return `${formatScopeLabel(scope, locale)} ${trimmed}`;
}

const scopeKey = (scope: AlertScope | null) => (scope ? `${scope.kind}:${scope.code}:${scope.more}` : null);

/** Shared label for a batch, or null unless every alert has the same scope. */
export function sharedBatchLabel(
  alerts: ScopeAlertInput[],
  favourites: ScopeFavourites,
  locale: SupportedLocale | undefined,
): string | null {
  if (!alerts.length) return null;
  const scopes = alerts.map(alert => alertScope(alert, favourites));
  const first = scopeKey(scopes[0]);
  if (!first || scopes.some(scope => scopeKey(scope) !== first)) return null;
  return formatScopeLabel(scopes[0]!, locale);
}
