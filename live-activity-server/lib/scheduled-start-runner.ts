/**
 * Sends due Live Activity push-to-start requests. Runs inside each poll cycle, so it
 * shares the existing once-a-minute external cron (no extra Vercel cron needed).
 */

import { sendLiveActivityStart } from "./apns.js";
import { swiftReferenceNow } from "./push-policy.js";
import {
  deleteScheduledStart,
  listDueScheduledStarts,
  recordScheduledStartAttempt,
} from "./scheduled-start-store.js";
import { buildContentState, refreshTripSnapshot } from "./trip-updater.js";
import type { ContentState, ScheduledStart } from "./types.js";
import { msg } from "./i18n/index.js";

/** Give up on a start that keeps failing (APNs outage, bad payload) after this many tries. */
const MAX_ATTEMPTS = 5;

export interface ScheduledStartResult {
  due: number;
  started: number;
  dropped: number;
  errors: number;
}

const dependencies = {
  listDueScheduledStarts, deleteScheduledStart, recordScheduledStartAttempt,
  refreshTripSnapshot, sendLiveActivityStart,
};

export function scheduledStartAlert(record: Pick<ScheduledStart, "payload"> & { locale?: string }): { title: string; body: string } {
  const { payload, locale } = record;
  const line = payload.lineName?.trim() || "GO";
  return {
    title: msg("scheduled_start.title", locale, { line }),
    body: msg("scheduled_start.body", locale, { from: payload.fromName, to: payload.toName }),
  };
}

function isUnrecoverable(error: unknown): boolean {
  const message = error instanceof Error ? error.message : String(error);
  return /HTTP 410|HTTP 400|BadDeviceToken|Unregistered|ExpiredToken|exceeds 4KB/.test(message);
}

export async function runScheduledStarts(
  overrides: Partial<typeof dependencies> = {},
  nowMs = Date.now()
): Promise<ScheduledStartResult> {
  const deps = { ...dependencies, ...overrides };
  const due = await deps.listDueScheduledStarts(Math.floor(nowMs / 1000));
  let started = 0;
  let dropped = 0;
  let errors = 0;

  for (const record of due) {
    try {
      // App was offline or the start kept failing until the trip was already over.
      if (swiftReferenceNow(nowMs) >= record.payload.arrivalDate || record.attempts >= MAX_ATTEMPTS) {
        await deps.deleteScheduledStart(record.sessionID);
        dropped += 1;
        continue;
      }

      let contentState: ContentState = record.contentState;
      try {
        const snapshot = await deps.refreshTripSnapshot(record.payload, record.contentState);
        contentState = buildContentState(snapshot, record.payload, "tracking", -1,
          record.contentState?.scheduledDepartureDate != null);
      } catch {
        // Start with the app's saved state; regular session polling refreshes it later.
      }

      await deps.sendLiveActivityStart({
        pushToStartToken: record.pushToStartToken,
        environment: record.environment,
        attributes: record.attributes,
        contentState,
        alert: scheduledStartAlert(record),
      });
      await deps.deleteScheduledStart(record.sessionID);
      started += 1;
      console.log(`[scheduled-start] started session=${record.sessionID.slice(0, 18)}`);
    } catch (error) {
      if (isUnrecoverable(error)) {
        await deps.deleteScheduledStart(record.sessionID);
        dropped += 1;
      } else {
        await deps.recordScheduledStartAttempt(record);
        errors += 1;
      }
      console.error(`[scheduled-start] session=${record.sessionID.slice(0, 18)}`, error instanceof Error ? error.message : error);
    }
  }

  return { due: due.length, started, dropped, errors };
}
