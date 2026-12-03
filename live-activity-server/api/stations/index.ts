import { stationAlertBrief } from '../../lib/station-alert-brief.js';
import { readStationPerformance } from '../../lib/station-performance.js';
import { readStationDirections } from '../../lib/station-direction-performance.js';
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
  if (searchParams.get("view") === "brief") {
    if (!code) { sendJson(res, 400, { error: "Station code required" }); return; }
    // Source freshness is checked independently from the longer-lived generated brief.
    res.setHeader("Cache-Control", "public, s-maxage=15, stale-while-revalidate=15");
    sendJson(res, 200, await stationAlertBrief(stationCatalog.find(station => station.code === code)!, searchParams.get("locale")));
    return;
  }
  if (searchParams.get("view") === "performance") {
    if (!code) { sendJson(res, 400, { error: "Station code required" }); return; }
    try {
      const [performance, directional] = await Promise.all([readStationPerformance(code), readStationDirections(code, stationCatalog)]);
      sendJson(res, 200, { ...performance, directional });
    }
    catch { sendJson(res, 503, { error: "Station performance temporarily unavailable" }); }
    return;
  }
  const snapshot = await readStationDashboard();
  if (!code) { sendJson(res, 200, snapshot); return; }
  const historyDaily = snapshot.stations.find(station => station.code === code)!.historyDaily;
  try { sendJson(res, 200, { ...snapshot, historyDaily, ...await stationDepartures(code) }); }
  catch { sendJson(res, 200, { ...snapshot, historyDaily, departures: [], departuresUpdatedAt: null, departuresError: "Live departures are temporarily unavailable." }); }
}
