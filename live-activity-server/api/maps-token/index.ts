import type { IncomingMessage, ServerResponse } from "node:http";
import { sendJson } from "../../lib/auth.js";
import { allowedMapOrigin, createMapsToken } from "../../lib/maps-token.js";

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  res.setHeader("Cache-Control", "private, no-store");
  res.setHeader("Vary", "Origin");
  const origin = allowedMapOrigin(typeof req.headers.origin === "string" ? req.headers.origin : undefined);
  if (!origin) { sendJson(res, 403, { error: "Origin not allowed" }); return; }
  res.setHeader("Access-Control-Allow-Origin", origin);
  res.setHeader("Access-Control-Allow-Methods", "GET, OPTIONS");
  if (req.method === "OPTIONS") { res.statusCode = 204; res.end(); return; }
  if (req.method !== "GET") { sendJson(res, 405, { error: "Method not allowed" }); return; }
  try { sendJson(res, 200, await createMapsToken(origin)); }
  catch { sendJson(res, 503, { error: "Maps authorization is temporarily unavailable" }); }
}
