/**
 * Cron poll for active Live Activity sessions.
 *
 * External cron (cron-job.org) can only fire once per minute. Each authorized hit
 * runs one poll cycle immediately, responds, then waitUntil runs follow-ups at
 * +15s / +30s / +45s so closed-app updates land ~every 15 seconds (maxDuration 60).
 *
 * The poll cycle itself lives in lib/poll-runner.ts — the single, alert-aware
 * implementation. It computes attentionUpdate() and attaches the ActivityKit
 * `alert` to high-signal pushes (platform change, delay, departed, approaching),
 * so milestone banners reach a rider whose app is fully closed. Keeping the logic
 * in one module avoids the drift that previously let this handler push silent
 * content-only updates (no alerts) while the shared runner stayed unused.
 */

import type { IncomingMessage, ServerResponse } from "node:http";
import { waitUntil } from "@vercel/functions";
import { assertCronAuthorized, handleError, sendJson } from "../../lib/auth.js";
import { runPollCycle } from "../../lib/poll-runner.js";
import { collectExternalHistory } from "../../lib/external-history.js";
import { collectPlannedClosures } from "../../lib/planned-closures.js";
import { collectStationObservations } from "../../lib/station-dashboard.js";
import { collectUnionPlatforms } from "../../lib/union-platforms.js";
import { cronUsesAggressiveFollowUps } from "../../lib/cron-mode.js";
import { qaShadowEnabled, runShadowQATick } from "../../lib/qa-runner.js";

/** Offsets from handler start for in-invocation follow-up polls (Pro / aggressive mode only). */
const FOLLOW_UP_OFFSETS_MS = [15_000, 30_000, 45_000];
/** Leave a few seconds to finish the last cycle before maxDuration 60. */
const FOLLOW_UP_BUDGET_MS = 55_000;

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  if (req.method !== "GET" && req.method !== "POST") {
    sendJson(res, 405, { error: "Method not allowed" });
    return;
  }

  try {
    assertCronAuthorized(req);

    // Independent public-feed archive. It must never delay or fail a rider's push.
    waitUntil(collectStationObservations().catch(error => {
      console.error("[station-dashboard] collection failed", error instanceof Error ? error.message : "Unknown error");
    }));
    waitUntil(collectExternalHistory().catch(error => {
      console.error("[external-history] collection failed", error instanceof Error ? error.message : "Unknown error");
    }));
    // GO construction notices: throttled inside to ~3 fetches of each line page a day.
    waitUntil(collectPlannedClosures().catch(error => {
      console.error("[planned-closures] collection failed", error instanceof Error ? error.message : "Unknown error");
    }));
    waitUntil(collectUnionPlatforms().catch(error => {
      console.error("[union-platforms] collection failed", error instanceof Error ? error.message : "Unknown error");
    }));
    if (qaShadowEnabled()) {
      waitUntil(runShadowQATick().catch(error => {
        console.error("[qa] tick failed", error instanceof Error ? error.message : "Unknown error");
      }));
    }
    const startedAt = Date.now();
    const first = await runPollCycle();
    const shouldRunFollowUps = first.sessions > 0 && cronUsesAggressiveFollowUps();

    // Answer the external cron quickly (< 1s execution time).
    sendJson(res, 200, {
      ok: true,
      ...first,
      followUpScheduled: shouldRunFollowUps,
    });

    // Follow-ups (+15s / +30s / +45s) only execute if LA_CRON_AGGRESSIVE_FOLLOWUPS=1 is set.
    // On Hobby/default, this does not run — saving >95% of Fluid compute.
    if (shouldRunFollowUps) {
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
    }
  } catch (error) {
    handleError(res, error);
  }
}
