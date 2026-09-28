import { attentionUpdate } from "../../../lib/attention-policy.js";
/**
 * Cron poll for active Live Activity sessions.
 *
 * External cron (cron-job.org) fires once per minute. Default (Hobby-safe): one poll
 * cycle per hit (~60s closed-app cadence). With LA_CRON_AGGRESSIVE_FOLLOWUPS=1,
 * waitUntil runs +15s / +30s / +45s follow-ups (~15s cadence, higher Fluid usage).
 */

import type { IncomingMessage, ServerResponse } from "node:http";
import { waitUntil } from "@vercel/functions";
import { assertCronAuthorized, handleError, sendJson } from "../../../lib/auth.js";
import { cronUsesAggressiveFollowUps } from "../../../lib/cron-mode.js";
import { assertContentStateSize, sendLiveActivityUpdate } from "../../../lib/apns.js";
import { decidePush, minPollIntervalMs, sessionInCrucialWindow } from "../../../lib/push-policy.js";
import {
  deleteSession,
  listActiveSessions,
  updateSessionAfterPush,
} from "../../../lib/session-store.js";
import {
  buildContentState,
  refreshTripSnapshot,
  shouldEndSession,
} from "../../../lib/trip-updater.js";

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
  /** Sessions currently inside a crucial window (boarding / approaching destination). */
  crucial: number;
}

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

async function runPollCycle(): Promise<PollCycleResult> {
  const sessions = await listActiveSessions();
  let pushed = 0;
  let skipped = 0;
  let ended = 0;
  let errors = 0;
  let crucial = 0;

  for (const session of sessions) {
    try {
      if (sessionInCrucialWindow(session)) crucial += 1;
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
        } catch (error) {
          // Activity already gone on device — still drop Redis so cron stops retrying.
          if (!isExpiredPushTokenError(error)) throw error;
          console.log(
            `[cron/poll] ${tripTag(session.payload)} APNs token expired on end — removing session=${session.sessionID.slice(0, 12)}`
          );
        }
        logDecision("END", session.payload, nextState, session.sessionID);
        await deleteSession(session.sessionID);
        ended += 1;
        continue;
      }

      const attention = attentionUpdate(session.lastContentState, nextState, session.payload, session.attentionHistory, undefined, session.notificationPreferences);
      const decision = decidePush(session.lastContentState, nextState);
      const needsFreshnessRefresh = session.lastPushedAt == null || Date.now() - session.lastPushedAt >= 90_000;
      if (!decision.shouldPush && !attention.alert && !needsFreshnessRefresh) {
        skipped += 1;
        continue;
      }

      await sendLiveActivityUpdate({
        pushToken: session.pushToken,
        environment: session.environment,
        contentState: nextState,
        event: "update",
        priority: attention.alert ? 10 : decision.priority,
        alert: attention.alert,
      });
      await updateSessionAfterPush(session.sessionID, nextState, attention.history);
      logDecision(
        attention.alert ? "PUSH+ALERT" : "PUSH",
        session.payload,
        nextState,
        session.sessionID,
        decision.reason
      );
      pushed += 1;
    } catch (error) {
      if (isExpiredPushTokenError(error)) {
        await deleteSession(session.sessionID);
        ended += 1;
        console.log(
          `[cron/poll] ${tripTag(session.payload)} APNs token expired — removed from store session=${session.sessionID.slice(0, 12)}`
        );
        continue;
      }
      errors += 1;
      console.error(`[cron/poll] ${tripTag(session.payload)} session=${session.sessionID.slice(0, 12)}`, error);
    }
  }

  return {
    sessions: sessions.length,
    pushed,
    skipped,
    ended,
    errors,
    crucial,
  };
}

/** APNs 410 / ExpiredToken — Live Activity dismissed or token rotated. */
function isExpiredPushTokenError(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error);
  return (
    message.includes("HTTP 410") ||
    message.includes("ExpiredToken") ||
    message.includes("Unregistered")
  );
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
    const aggressive = cronUsesAggressiveFollowUps();
    // Phase-gated: even on Hobby, run ~15s follow-ups while a trip is in a
    // crucial window (boarding / approaching destination) to keep those moments fresh.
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

    // +15 / +30 / +45 from handler start (~15s closed-app cadence during crucial windows).
    {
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
