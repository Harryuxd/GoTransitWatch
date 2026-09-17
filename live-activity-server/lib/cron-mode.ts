/**
 * Cron polling cadence for Live Activity push updates.
 *
 * Default (Hobby-safe): one poll cycle per external cron hit (~1/min) — no long-lived
 * waitUntil follow-ups (~75% less Fluid compute vs aggressive mode).
 *
 * Set LA_CRON_AGGRESSIVE_FOLLOWUPS=1 on Vercel Pro (or when budget allows) for +15s
 * / +30s / +45s in-invocation follow-ups (~15s closed-app cadence).
 */
export function cronUsesAggressiveFollowUps(): boolean {
  const raw = process.env.LA_CRON_AGGRESSIVE_FOLLOWUPS?.trim().toLowerCase();
  return raw === "1" || raw === "true" || raw === "yes";
}
