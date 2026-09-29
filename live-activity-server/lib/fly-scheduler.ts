/**
 * Fly.io: always-on 15s poll loop (replaces Vercel waitUntil + external cron).
 */

import { runPollCycle } from "./poll-runner.js";

const ACTIVE_INTERVAL_MS = 15_000;
/** When no sessions are registered, poll less often (cheap Redis list only). */
const IDLE_INTERVAL_MS = 60_000;

export function shouldUseInternalScheduler(): boolean {
  return (
    process.env.FLY_LIVE_ACTIVITY_SCHEDULER === "1" ||
    Boolean(process.env.FLY_APP_NAME?.trim())
  );
}

let pollInFlight = false;

async function tick(): Promise<number> {
  if (pollInFlight) {
    return ACTIVE_INTERVAL_MS;
  }
  pollInFlight = true;
  try {
    const result = await runPollCycle();
    return result.sessions > 0 ? ACTIVE_INTERVAL_MS : IDLE_INTERVAL_MS;
  } catch (error) {
    console.error("[fly-scheduler] poll cycle failed", error);
    return ACTIVE_INTERVAL_MS;
  } finally {
    pollInFlight = false;
  }
}

export function startFlyPollScheduler(): void {
  if (!shouldUseInternalScheduler()) {
    return;
  }

  console.log(
    `[fly-scheduler] started (${ACTIVE_INTERVAL_MS / 1000}s active / ${IDLE_INTERVAL_MS / 1000}s idle)`
  );

  const loop = async (): Promise<void> => {
    const delayMs = await tick();
    setTimeout(() => {
      void loop();
    }, delayMs);
  };

  void loop();
}
