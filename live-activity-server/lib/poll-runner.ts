/**
 * Shared Live Activity poll cycle — used by the Vercel cron handlers.
 */

import { recordPollUsage } from "./live-activity-stats.js";
import { runFavouriteAlertPoll } from "./favourite-alert-poller.js";
import { runScheduledStarts, type ScheduledStartResult } from "./scheduled-start-runner.js";
import { attentionUpdate } from "./attention-policy.js";
import {
  assertContentStateSize,
  formatApnsIDs,
  sendLiveActivityUpdate,
  sendTripNotificationPush,
  type ApnsDeliveryIDs,
} from "./apns.js";
import { decidePush, keepAlivePlan, minPollIntervalMs, rideInProgress, sessionInCrucialWindow, sessionPollingHasStarted, swiftReferenceNow } from "./push-policy.js";
import {
  deleteSession,
  listActiveSessions,
  updateSessionAfterPush,
} from "./session-store.js";
import {
  buildContentState,
  refreshTripSnapshot,
  shouldEndSession,
} from "./trip-updater.js";

export interface PollCycleResult {
  /** Sessions inside the polling window, used to select active scheduler cadence. */
  sessions: number;
  /** Registered early saves waiting for their 30-minute window. */
  deferred: number;
  pushed: number;
  skipped: number;
  ended: number;
  errors: number;
  /** Sessions currently inside a crucial window (boarding / approaching destination). */
  crucial: number;
  favouriteAlerts: { subscriptions: number; pushed: number; errors: number };
  scheduledStarts: ScheduledStartResult;
}

export function tripTag(payload: { tripNumber: string | null }): string {
  const trip = payload.tripNumber?.trim();
  return trip ? `#${trip}` : "#?";
}

export function logPollDecision(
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

export function isExpiredPushTokenError(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error);
  return (
    message.includes("HTTP 410") ||
    message.includes("ExpiredToken") ||
    message.includes("Unregistered")
  );
}

/** APNs rejects a token sent to the other environment (sandbox vs production) this way. */
export function isWrongEnvironmentTokenError(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error);
  return message.includes("BadDeviceToken");
}

type ApnsEnvironment = "sandbox" | "production";

/**
 * Sends to the session's registered environment, then once to the other on BadDeviceToken.
 * A Release build signed for development (e.g. run from Xcode) registers as production
 * but holds sandbox tokens, so every update would otherwise fail for the whole trip.
 * Returns the environment that worked when it differs from the registered one.
 */
async function sendWithEnvironmentFallback(
  send: (environment: ApnsEnvironment) => Promise<unknown>,
  registered: ApnsEnvironment
): Promise<ApnsEnvironment | undefined> {
  try {
    await send(registered);
    return undefined;
  } catch (error) {
    if (!isWrongEnvironmentTokenError(error)) throw error;
    const other: ApnsEnvironment = registered === "production" ? "sandbox" : "production";
    await send(other);
    return other;
  }
}

const pollDependencies = {
  runFavouriteAlertPoll, runScheduledStarts, listActiveSessions, refreshTripSnapshot,
  sendLiveActivityUpdate, sendTripNotificationPush, deleteSession, updateSessionAfterPush,
};

export async function runPollCycle(
  overrides: Partial<typeof pollDependencies> = {},
  nowMs = Date.now()
): Promise<PollCycleResult> {
  const dependencies = { ...pollDependencies, ...overrides };
  // Favourite alerts are independent of Live Activity sessions and poll while idle.
  const favouriteAlertTask = dependencies.runFavouriteAlertPoll().catch(error => {
    console.error("[favourite-alerts] poll failed", error instanceof Error ? error.message : "Unknown error");
    return { subscriptions: 0, pushed: 0, errors: 1 };
  });
  const scheduledStartTask = dependencies.runScheduledStarts().catch(error => {
    console.error("[scheduled-start] run failed", error instanceof Error ? error.message : "Unknown error");
    return { due: 0, started: 0, dropped: 0, errors: 1 };
  });
  const registered = await dependencies.listActiveSessions();
  const sessions = registered.filter(session => sessionPollingHasStarted(session, nowMs));
  let pushed = 0;
  let skipped = 0;
  let ended = 0;
  let errors = 0;
  let crucial = 0;

  for (const session of sessions) {
    try {
      const inCrucialWindow = sessionInCrucialWindow(session, nowMs);
      if (inCrucialWindow) crucial += 1;
      const waitMs = minPollIntervalMs(session.lastPushedAt);
      if (waitMs > 0) {
        skipped += 1;
        continue;
      }

      const fetchStartedAt = swiftReferenceNow();
      const snapshot = await dependencies.refreshTripSnapshot(session.payload, session.lastContentState);
      const previousLastPassed = session.lastContentState?.lastPassedIndex ?? -1;
      const nextState = {
        ...buildContentState(snapshot, session.payload, session.kind, previousLastPassed,
          session.contentState?.scheduledDepartureDate != null),
        observedAt: fetchStartedAt,
      };
      assertContentStateSize(nextState);

      if (shouldEndSession(session.payload, snapshot, session.kind)) {
        try {
          await sendWithEnvironmentFallback(environment => dependencies.sendLiveActivityUpdate({
            pushToken: session.pushToken,
            environment,
            contentState: nextState,
            event: "end",
            priority: 10,
          }), session.environment);
        } catch (error) {
          if (!isExpiredPushTokenError(error)) throw error;
          console.log(
            `[cron/poll] ${tripTag(session.payload)} APNs token expired on end — removing session=${session.sessionID.slice(0, 12)}`
          );
        }
        logPollDecision("END", session.payload, nextState, session.sessionID);
        await dependencies.deleteSession(session.sessionID);
        ended += 1;
        continue;
      }

      const attention = attentionUpdate(
        session.lastContentState,
        nextState,
        session.payload,
        session.attentionHistory,
        undefined,
        session.notificationPreferences,
        snapshot.isUnverifiedGhost ?? false,
        session.locale
      );
      const decision = decidePush(session.lastContentState, nextState, nowMs);
      const riding = rideInProgress(nextState, nowMs);
      const keepAlive = keepAlivePlan(inCrucialWindow || riding);
      const needsFreshnessRefresh =
        session.lastPushedAt == null || Date.now() - session.lastPushedAt >= keepAlive.intervalMs;
      if (!decision.shouldPush && !attention.alert && !needsFreshnessRefresh) {
        skipped += 1;
        continue;
      }

      // Quiet alerts skip the Live Activity alert (which expands the Island) and go out
      // as an ordinary notification instead. Without a device token they fall back to
      // the Live Activity alert so a closed-app rider still hears about it.
      const quietToken = attention.alert?.quiet ? session.alertPushToken : null;
      const islandAlert = quietToken ? undefined : attention.alert;
      const delivery: { ids: ApnsDeliveryIDs | null } = { ids: null };
      const correctedEnvironment = await sendWithEnvironmentFallback(async environment => {
        const ids = await dependencies.sendLiveActivityUpdate({
        pushToken: session.pushToken,
        environment,
        contentState: nextState,
        event: "update",
        // Schedule fallback carries no cached position, so it may stay fresh (not greyed).
        hasLiveUpdate: snapshot.hasLiveUpdate !== false || snapshot.scheduleFallback === true,
        staleWindowSeconds: keepAlive.staleWindowSeconds,
        // Keep-alives (no-op) and anything in a crucial window must actually reach a locked
        // phone; priority 5 is only left for minor changes far from boarding.
        priority: attention.alert || riding || inCrucialWindow || !decision.shouldPush ? 10 : decision.priority,
        alert: islandAlert ? { title: islandAlert.title, body: islandAlert.body, sound: islandAlert.sound } : undefined,
        });
        delivery.ids = ids ?? null;
      }, session.environment);
      if (correctedEnvironment) {
        console.log(
          `[cron/poll] ${tripTag(session.payload)} token belongs to ${correctedEnvironment}, not ${session.environment} — switched session=${session.sessionID.slice(0, 12)}`
        );
      }
      if (quietToken && attention.alert) {
        try {
          await dependencies.sendTripNotificationPush({
            pushToken: quietToken,
            environment: correctedEnvironment ?? session.environment,
            title: attention.alert.title,
            body: attention.alert.body,
            sound: attention.alert.sound,
            collapseID: `${session.sessionID.slice(0, 40)}-${attention.alert.title}`.slice(0, 64),
          });
        } catch (error) {
          console.error(`[cron/poll] ${tripTag(session.payload)} trip notification push failed`, error);
        }
      }
      await dependencies.updateSessionAfterPush(session.sessionID, nextState, attention.history, correctedEnvironment);
      logPollDecision(
        attention.alert ? "PUSH+ALERT" : "PUSH",
        session.payload,
        nextState,
        session.sessionID,
        `${decision.reason}${delivery.ids ? ` ${formatApnsIDs(delivery.ids)}` : ""}`
      );
      pushed += 1;
    } catch (error) {
      if (isExpiredPushTokenError(error)) {
        await dependencies.deleteSession(session.sessionID);
        ended += 1;
        console.log(
          `[cron/poll] ${tripTag(session.payload)} APNs token expired — removed from store session=${session.sessionID.slice(0, 12)}`
        );
        continue;
      }
      errors += 1;
      console.error(
        `[cron/poll] ${tripTag(session.payload)} session=${session.sessionID.slice(0, 12)}`,
        error
      );
    }
  }

  await recordPollUsage({ pushed, ended });
  return {
    sessions: sessions.length,
    deferred: registered.length - sessions.length,
    pushed,
    skipped,
    ended,
    errors,
    crucial,
    favouriteAlerts: await favouriteAlertTask,
    scheduledStarts: await scheduledStartTask,
  };
}
