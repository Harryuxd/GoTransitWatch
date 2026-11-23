import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "../../lib/auth.js";
import { stationHistoryHandler } from "../../lib/station-history-handler.js";
import { readStationDashboard, stationCatalog, stationDepartures } from "../../lib/station-dashboard.js";

/** Public, read-only and deliberately separated from all authenticated rider APIs. */
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  // vercel.json rewrites /api/stations/history here; req.url may be either side of the rewrite.
  const { pathname, searchParams } = new URL(req.url ?? "/", "http://localhost");
  if (/\/history\/?$/.test(pathname) || searchParams.get("view") === "history") {
    await stationHistoryHandler(req, res);
    return;
  }
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
  res.setHeader("Cache-Control", "public, s-maxage=30, stale-while-revalidate=60");
  if (req.method === "OPTIONS") { res.statusCode = 204; res.end(); return; }
  if (req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
  const code = searchParams.get("code")?.trim().toUpperCase();
  if (code && !stationCatalog.some(s => s.code === code)) { sendJson(res, 404, { error: "Unknown station" }); return; }
  const snapshot = await readStationDashboard();
  if (!code) { sendJson(res, 200, snapshot); return; }
  const historyDaily = snapshot.stations.find(station => station.code === code)!.historyDaily;
  try { sendJson(res, 200, { ...snapshot, historyDaily, ...await stationDepartures(code) }); }
  catch { sendJson(res, 200, { ...snapshot, historyDaily, departures: [], departuresUpdatedAt: null, departuresError: "Live departures are temporarily unavailable." }); }
}
