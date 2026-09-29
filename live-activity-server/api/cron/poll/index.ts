/**
 * Cron poll for active Live Activity sessions.
 *
 * Vercel: external cron (cron-job.org) once/min + optional waitUntil follow-ups.
 * Fly.io: internal 15s scheduler in lib/fly-scheduler.ts; this route is manual/debug only.
 */

import type { IncomingMessage, ServerResponse } from "node:http";
import { waitUntil } from "@vercel/functions";
import { assertCronAuthorized, handleError, sendJson } from "../../../lib/auth.js";
import { cronUsesAggressiveFollowUps } from "../../../lib/cron-mode.js";
import { shouldUseInternalScheduler } from "../../../lib/fly-scheduler.js";
import { runPollCycle } from "../../../lib/poll-runner.js";

const FOLLOW_UP_OFFSETS_MS = [15_000, 30_000, 45_000];
const FOLLOW_UP_BUDGET_MS = 55_000;

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  if (req.method !== "GET" && req.method !== "POST") {
    sendJson(res, 405, { error: "Method not allowed" });
    return;
  }

  try {
    assertCronAuthorized(req);

    const first = await runPollCycle();

    if (shouldUseInternalScheduler()) {
      sendJson(res, 200, {
        ok: true,
        ...first,
        mode: "fly-internal",
        note: "Background scheduler owns follow-ups; disable cron-job.org when on Fly.",
      });
      return;
    }

    const startedAt = Date.now();
    const aggressive = cronUsesAggressiveFollowUps();
    const runFollowUps = (aggressive || first.crucial > 0) && first.sessions > 0;
    const mode = aggressive ? "aggressive" : first.crucial > 0 ? "crucial" : "hobby";
    sendJson(res, 200, {
      ok: true,
      ...first,
      mode,
      followUpScheduled: runFollowUps,
    });

    if (!runFollowUps) {
      return;
    }

    waitUntil(
      (async () => {
        for (const offsetMs of FOLLOW_UP_OFFSETS_MS) {
          const delay = offsetMs - (Date.now() - startedAt);
          if (delay > 0) {
            await new Promise((resolve) => setTimeout(resolve, delay));
          }
          if (Date.now() - startedAt > FOLLOW_UP_BUDGET_MS) break;
          const followUp = await runPollCycle();
          console.log(`[cron/poll] +${Math.round(offsetMs / 1000)}s follow-up`, followUp);
          if (followUp.sessions === 0) break;
        }
      })()
    );
  } catch (error) {
    handleError(res, error);
  }
}
