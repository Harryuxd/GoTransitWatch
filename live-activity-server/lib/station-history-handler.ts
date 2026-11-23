import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "./auth.js";
import { HISTORY_SOURCE, historyStatus, readExternalHistory, type ExternalHistory, type HistoryAttempt } from "./external-history.js";
import { ownHistoryStale, readOwnHistory, type OwnHistory } from "./own-history.js";
import { stationCatalog } from "./station-dashboard.js";

export interface HistorySources {
  publisher: () => Promise<{ value: ExternalHistory | null; attempt: HistoryAttempt | null }>;
  own: () => Promise<OwnHistory | null>;
}
const sources: HistorySources = { publisher: () => readExternalHistory(), own: () => readOwnHistory() };
const normalized = (trip: string) => trip.trim().toUpperCase().replace(/^0+(?=\d)/, "");

/**
 * One response uses one source: the publisher while current, else our own records, else the
 * publisher's last copy. Our own records need `own=1`, because released clients credit every
 * figure to the publisher. Without it the response is unchanged.
 */
export async function historyResponse(params: URLSearchParams, lineCodes: string[] | null,
  from: HistorySources = sources, now = new Date()): Promise<Record<string, unknown>> {
  const { value, attempt } = await from.publisher();
  const status = historyStatus(value, attempt, now), lastAttemptAt = attempt?.attemptedAt ?? null;
  const own = params.get("own") === "1" && status !== "ok" ? await from.own() : null;
  const trip = params.has("trip") ? normalized(params.get("trip")!) : null;
  // By station: whole-trip metrics for the station's lines. By trip: the matching train only.
  const select = <L extends { lineCode: string }, T extends { lineCode: string; tripNumber: string }>(lines: L[], trips: T[]) => ({
    lines: lineCodes ? lines.filter(l => lineCodes.includes(l.lineCode)) : lines,
    trips: trip != null ? trips.filter(t => normalized(t.tripNumber) === trip) : lineCodes ? trips.filter(t => lineCodes.includes(t.lineCode)) : [],
  });
  if (own) {
    const stale = ownHistoryStale(own, now);
    return { ...own, available: true, stale, status: stale ? "stale" : "ok", lastAttemptAt: null, ...select(own.lines, own.trips) };
  }
  if (!value) return { available: false, source: HISTORY_SOURCE, lines: [], trips: [], status, lastAttemptAt };
  return { ...value, available: true, stale: status !== "ok", status, lastAttemptAt, ...select(value.lines, value.trips) };
}

/** GET /api/stations/history, served by api/stations (Vercel Hobby allows 12 functions). */
export async function stationHistoryHandler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
  res.setHeader("Cache-Control", "public, s-maxage=300, stale-while-revalidate=300");
  if (req.method === "OPTIONS") { res.statusCode = 204; res.end(); return; }
  if (req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
  const params = new URL(req.url ?? "/", "http://localhost").searchParams;
  const code = params.get("code")?.trim().toUpperCase();
  const station = code ? stationCatalog.find(s => s.code === code) : null;
  if (code && !station) { sendJson(res, 404, { error: "Unknown station" }); return; }
  sendJson(res, 200, await historyResponse(params, station ? station.lines : null));
}
