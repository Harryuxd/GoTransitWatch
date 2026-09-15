/**
 * Ask GO cloud budget — caps Gemini spend so a $20/mo API budget isn't blown.
 * Uses Upstash Redis when configured; if Redis is missing, only ASSISTANT_DISABLED
 * can hard-stop cloud. Soft-fails with a rider-friendly capacity message.
 */

import { Redis } from "@upstash/redis";

const DEFAULT_GLOBAL_MONTHLY_LIMIT = 8_000;

function monthStamp(now = new Date()): string {
  // America/Toronto calendar month — matches iOS GOAssistantQuota.
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Toronto",
    year: "numeric",
    month: "2-digit",
  }).formatToParts(now);
  const year = parts.find((p) => p.type === "year")?.value ?? "0000";
  const month = parts.find((p) => p.type === "month")?.value ?? "01";
  return `${year}-${month}`;
}

function redisOrNull(): Redis | null {
  const url = process.env.UPSTASH_REDIS_REST_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) return null;
  return new Redis({ url, token });
}

export function isAssistantDisabled(): boolean {
  const flag = (process.env.ASSISTANT_DISABLED ?? "").trim().toLowerCase();
  return flag === "1" || flag === "true" || flag === "yes";
}

export function globalMonthlyLimit(): number {
  const raw = process.env.ASSISTANT_GLOBAL_MONTHLY_LIMIT?.trim();
  const parsed = raw ? Number.parseInt(raw, 10) : DEFAULT_GLOBAL_MONTHLY_LIMIT;
  return Number.isFinite(parsed) && parsed > 0 ? parsed : DEFAULT_GLOBAL_MONTHLY_LIMIT;
}

export const ASSISTANT_CAPACITY_MESSAGE =
  "Cloud Ask GO is at capacity for this month. On-device Apple Intelligence still works when available — otherwise try again next month.";

/**
 * Atomically reserve one cloud Ask GO slot for the current Toronto month.
 * Returns ok:false when disabled or over the global budget.
 */
export async function reserveAssistantSlot(): Promise<
  { ok: true; used: number; limit: number } | { ok: false; reason: "disabled" | "capacity"; used?: number; limit: number }
> {
  const limit = globalMonthlyLimit();
  if (isAssistantDisabled()) {
    return { ok: false, reason: "disabled", limit };
  }

  const client = redisOrNull();
  if (!client) {
    // No Redis → allow (dev) but rely on per-device monthly caps + ASSISTANT_DISABLED kill switch.
    return { ok: true, used: 0, limit };
  }

  const key = `assistant:cloud:month:${monthStamp()}`;
  const used = await client.incr(key);
  if (used === 1) {
    // Keep ~40 days so the counter survives month boundaries cleanly.
    await client.expire(key, 60 * 60 * 24 * 40);
  }

  if (used > limit) {
    return { ok: false, reason: "capacity", used, limit };
  }
  return { ok: true, used, limit };
}
