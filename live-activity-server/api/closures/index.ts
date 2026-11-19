import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "../../lib/auth.js";
import { NOTICE_BASE, NOTICE_LINES, readPlannedClosures, upcomingClosures } from "../../lib/planned-closures.js";

/**
 * Public, read-only list of upcoming GO train line closures parsed from GO's
 * construction-notice pages. Served from the cron-refreshed cache only; a rider
 * request never reaches gotransit.com. Optional `?line=KI` filter.
 */
export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
  res.setHeader("Cache-Control", "public, s-maxage=1800, stale-while-revalidate=3600");
  if (req.method === "OPTIONS") { res.statusCode = 204; res.end(); return; }
  if (req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
  const lineCode = new URL(req.url ?? "/", "http://localhost").searchParams.get("line")?.trim().toUpperCase();
  if (lineCode && !NOTICE_LINES.some(l => l.code === lineCode)) { sendJson(res, 404, { error: "Unknown line" }); return; }
  const snapshot = await readPlannedClosures();
  if (!snapshot) { sendJson(res, 200, { version: 1, available: false, source: NOTICE_BASE, updatedAt: null, closures: [] }); return; }
  const closures = upcomingClosures(snapshot.closures).filter(c => !lineCode || c.lineCode === lineCode);
  sendJson(res, 200, { version: 1, available: true, source: NOTICE_BASE, updatedAt: snapshot.updatedAt, closures });
}
