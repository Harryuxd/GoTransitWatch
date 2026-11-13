import type { IncomingMessage } from "node:http";
import { createHash, timingSafeEqual } from "node:crypto";

/** Constant-time comparison so response timing cannot reveal how much of a secret matched. */
function secretsMatch(provided: string | null, expected: string): boolean {
  if (!provided) return false;
  const digest = (value: string) => createHash("sha256").update(value).digest();
  return timingSafeEqual(digest(provided), digest(expected));
}

export function readBearerToken(req: IncomingMessage): string | null {
  const header = req.headers.authorization;
  if (!header?.startsWith("Bearer ")) return null;
  return header.slice("Bearer ".length).trim();
}

export function assertAuthorized(req: IncomingMessage): void {
  const secret = process.env.LIVE_ACTIVITY_PUSH_SECRET?.trim();
  if (!secret) {
    throw new Error("LIVE_ACTIVITY_PUSH_SECRET is not configured");
  }
  const token = readBearerToken(req);
  if (!secretsMatch(token, secret)) {
    const err = new Error("Unauthorized");
    (err as Error & { statusCode?: number }).statusCode = 401;
    throw err;
  }
}

export function assertCronAuthorized(req: IncomingMessage): void {
  const cronSecret = process.env.CRON_SECRET?.trim();
  if (!cronSecret) {
    throw new Error("CRON_SECRET is not configured");
  }
  const token = readBearerToken(req);
  if (!secretsMatch(token, cronSecret)) {
    const err = new Error("Unauthorized cron");
    (err as Error & { statusCode?: number }).statusCode = 401;
    throw err;
  }
}

export async function readJsonBody<T>(req: IncomingMessage, maxBytes = Infinity): Promise<T> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    const buffer = typeof chunk === "string" ? Buffer.from(chunk) : chunk;
    size += buffer.length;
    if (size > maxBytes) {
      throw Object.assign(new Error("Request body too large"), { statusCode: 413 });
    }
    chunks.push(buffer);
  }
  const raw = Buffer.concat(chunks).toString("utf8");
  if (!raw.trim()) {
    throw new Error("Empty request body");
  }
  return JSON.parse(raw) as T;
}

export function sendJson(
  res: { statusCode: number; setHeader: (k: string, v: string) => void; end: (b?: string) => void },
  status: number,
  body: unknown
): void {
  res.statusCode = status;
  res.setHeader("Content-Type", "application/json");
  res.end(JSON.stringify(body));
}

export function handleError(
  res: { statusCode: number; setHeader: (k: string, v: string) => void; end: (b?: string) => void },
  error: unknown
): void {
  const status =
    typeof error === "object" && error !== null && "statusCode" in error
      ? Number((error as { statusCode?: number }).statusCode) || 500
      : 500;
  // 5xx details can include upstream (Redis, APNs, Metrolinx) internals; log them, return a generic message.
  if (status >= 500) {
    console.error("[ERROR]", error);
    sendJson(res, status, { error: "Internal error" });
    return;
  }
  const message = error instanceof Error ? error.message : "Request failed";
  sendJson(res, status, { error: message });
}
