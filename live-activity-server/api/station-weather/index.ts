import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "../../lib/auth.js";
import { stationCatalog } from "../../lib/station-dashboard.js";
import { getStationWeather } from "../../lib/station-weather.js";

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Cache-Control", "public, s-maxage=300, stale-while-revalidate=60");
  if (req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
  const code = new URL(req.url ?? "/", "http://localhost").searchParams.get("code")?.toUpperCase();
  if (!code || !stationCatalog.some(station => station.code === code)) { sendJson(res, 404, { error: "Unknown station" }); return; }
  try { sendJson(res, 200, { weather: await getStationWeather(code) }); }
  catch { res.setHeader("Cache-Control", "no-store"); sendJson(res, 503, { error: "Weather is temporarily unavailable" }); }
}
