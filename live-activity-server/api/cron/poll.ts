/**
 * Cron poll for active Live Activity sessions.
 *
 * External cron (cron-job.org) can only fire once per minute. Each authorized hit
 * polls immediately, responds, then waitUntil runs follow-ups at +15s / +30s / +45s
 * so closed-app updates land ~every 15 seconds (maxDuration 60).
 */

import type { IncomingMessage, ServerResponse } from "node:http";
import { waitUntil } from "@vercel/functions";
import { assertCronAuthorized, handleError, sendJson } from "../../lib/auth.js";
import { assertContentStateSize, sendLiveActivityUpdate } from "../../lib/apns.js";
import { decidePush, minPollIntervalMs } from "../../lib/push-policy.js";
import {
  deleteSession,
  listActiveSessions,
  updateSessionAfterPush,
} from "../../lib/session-store.js";
import {
  buildContentState,
  refreshTripSnapshot,
  shouldEndSession,
} from "../../lib/trip-updater.js";

/** Offsets from handler start for in-invocation follow-up polls. */
const FOLLOW_UP_OFFSETS_MS = [15_000, 30_000, 45_000];
/** Leave a few seconds to finish the last cycle before maxDuration 60. */
const FOLLOW_UP_BUDGET_MS = 55_000;

interface PollCycleResult {
  sessions: number;
  pushed: number;
  skipped: number;
  ended: number;
  errors: number;
}

async function runPollCycle(): Promise<PollCycleResult> {
  const sessions = await listActiveSessions();
  let pushed = 0;
  let skipped = 0;
  let ended = 0;
  let errors = 0;

  for (const session of sessions) {
    try {
      const waitMs = minPollIntervalMs(session.lastPushedAt);
      if (waitMs > 0) {
        skipped += 1;
        continue;
      }

      const snapshot = await refreshTripSnapshot(session.payload, session.lastContentState);
      const previousLastPassed = session.lastContentState?.lastPassedIndex ?? -1;
      const nextState = buildContentState(
        snapshot,
        session.payload,
        session.kind,
        previousLastPassed
      );
      assertContentStateSize(nextState);

      if (shouldEndSession(session.payload, snapshot, session.kind)) {
        await sendLiveActivityUpdate({
          pushToken: session.pushToken,
          environment: session.environment,
          contentState: nextState,
          event: "end",
          priority: 10,
        });
        await deleteSession(session.sessionID);
        ended += 1;
        continue;
      }

      const decision = decidePush(session.lastContentState, nextState);
      if (!decision.shouldPush) {
        skipped += 1;
        continue;
      }

      await sendLiveActivityUpdate({
        pushToken: session.pushToken,
        environment: session.environment,
        contentState: nextState,
        event: "update",
        priority: decision.priority,
      });
      await updateSessionAfterPush(session.sessionID, nextState);
      pushed += 1;
    } catch (error) {
      errors += 1;
      console.error(`[cron/poll] session ${session.sessionID}`, error);
    }
  }

  return {
    sessions: sessions.length,
    pushed,
    skipped,
    ended,
    errors,
  };
}

export default async function handler(req: IncomingMessage, res: ServerResponse): Promise<void> {
  if (req.method !== "GET" && req.method !== "POST") {
    sendJson(res, 405, { error: "Method not allowed" });
    return;
  }

  try {
    assertCronAuthorized(req);

    const startedAt = Date.now();
    const first = await runPollCycle();

    // Answer the external cron quickly (cron-job.org times out at ~30s).
    sendJson(res, 200, {
      ok: true,
      ...first,
      followUpScheduled: first.sessions > 0,
    });

    // +15 / +30 / +45 from handler start so closed-app cadence matches the 15s app poll.
    if (first.sessions > 0) {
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
