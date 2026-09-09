import type { IncomingMessage } from "node:http";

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
  if (!token || token !== secret) {
    const err = new Error("Unauthorized");
    (err as Error & { statusCode?: number }).statusCode = 401;
    throw err;
  }
}

export function assertCronAuthorized(req: IncomingMessage): void {
  const cronSecret = process.env.CRON_SECRET?.trim();
  if (!cronSecret) {
    // Local dev — allow when CRON_SECRET unset.
    return;
  }
  const auth = req.headers.authorization;
  if (auth !== `Bearer ${cronSecret}`) {
    const err = new Error("Unauthorized cron");
    (err as Error & { statusCode?: number }).statusCode = 401;
    throw err;
  }
}

export async function readJsonBody<T>(req: IncomingMessage): Promise<T> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) {
    chunks.push(typeof chunk === "string" ? Buffer.from(chunk) : chunk);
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
  const message = error instanceof Error ? error.message : "Internal error";
  sendJson(res, status, { error: message });
}
