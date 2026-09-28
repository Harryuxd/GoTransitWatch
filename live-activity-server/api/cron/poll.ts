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

/**
 * Correlation tag matching the app's diagnostics log (which tags entries `#<trip>`).
 * Paste an in-app export next to `vercel logs` filtered on the same `#<trip>` to
 * line up client and server next-stop decisions 1:1.
 */
function tripTag(payload: { tripNumber: string | null }): string {
  const trip = payload.tripNumber?.trim();
  return trip ? `#${trip}` : "#?";
}

/**
 * One structured line per push/end so the Vercel dashboard shows the same inputs
 * the app logs under `[APP] LA next-stop resolved`. `nextSpine` is the index-based
 * next stop — the exact value that surfaced a skipped express stop in trip 3818.
 */
function logDecision(
  event: string,
  payload: { tripNumber: string | null; fromCode: string; toCode: string },
  state: {
    stopCodes: string[];
    lastPassedIndex: number;
    prevStopCode?: string | null;
    nextStopCode?: string | null;
    statusLabel?: string;
  },
  sessionID: string,
  reason?: string
): void {
  const idx = state.lastPassedIndex;
  const nextSpine =
    idx >= -1 && idx + 1 < state.stopCodes.length ? state.stopCodes[idx + 1] : "—";
  console.log(
    `[cron/poll] ${tripTag(payload)} ${event}${reason ? ` (${reason})` : ""} ` +
      `spineIdx=${idx} nextSpine=${nextSpine} ` +
      `glancePrev=${state.prevStopCode ?? "—"} glanceNext=${state.nextStopCode ?? "—"} ` +
      `spine=${state.stopCodes.join(">")} status=${state.statusLabel ?? "—"} ` +
      `session=${sessionID.slice(0, 12)}`
  );
}

/** Check if an APNs error indicates the token is no longer active (410, ExpiredToken, etc.). */
function isApnsTokenExpired(error: unknown): boolean {
  if (!(error instanceof Error)) return false;
  const msg = error.message.toLowerCase();
  return (
    msg.includes("410") ||
    msg.includes("expiredtoken") ||
    msg.includes("baddevicetoken") ||
    msg.includes("unregistered")
  );
}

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
        try {
          await sendLiveActivityUpdate({
            pushToken: session.pushToken,
            environment: session.environment,
            contentState: nextState,
            event: "end",
            priority: 10,
          });
        } catch (endError) {
          if (isApnsTokenExpired(endError)) {
            console.log(`[cron/poll] ${tripTag(session.payload)} token expired during end; cleaning up session=${session.sessionID.slice(0, 12)}`);
          } else {
            throw endError;
          }
        }
        logDecision("END", session.payload, nextState, session.sessionID);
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
      logDecision("PUSH", session.payload, nextState, session.sessionID, decision.reason);
      pushed += 1;
    } catch (error) {
      if (isApnsTokenExpired(error)) {
        console.log(`[cron/poll] ${tripTag(session.payload)} token expired; cleaning up session=${session.sessionID.slice(0, 12)}`);
        await deleteSession(session.sessionID).catch(() => {});
        ended += 1;
      } else {
        errors += 1;
        console.error(`[cron/poll] ${tripTag(session.payload)} session=${session.sessionID.slice(0, 12)}`, error);
      }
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
