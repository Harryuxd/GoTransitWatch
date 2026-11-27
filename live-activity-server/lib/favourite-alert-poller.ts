import { createHash, randomUUID } from "node:crypto";
import { msg } from "./i18n/index.js";
import { APNsAlertError, sendFavouriteAlertPush } from "./apns.js";
import { fetchFavouriteAlertFeeds } from "./go-transit.js";
import { labelledAlertTitle, sharedBatchLabel } from "./alert-scope-label.js";
import { matchingNewAlerts, parseFavouriteAlerts, type AlertSubscription, type FavouriteAlert } from "./favourite-alerts.js";
import { alertRedis, listAlertSubscriptions, getAlertSubscription, deleteAlertSubscription, deliveredAlerts, recordDeliveredAlerts } from "./alert-subscription-store.js";

/** Alerts from GO's service + information feeds, one per fingerprint. */
export function currentFavouriteAlerts(feeds: unknown[]): FavouriteAlert[] {
  return [...new Map(feeds.flatMap(parseFavouriteAlerts).map(a => [a.fingerprint, a])).values()];
}

/** Record delivery only after APNs accepts; failures remain eligible for retry. */
export async function deliverSubscriptionAlerts(
  subscription: AlertSubscription,
  alerts: FavouriteAlert[],
  dependencies: {
    delivered: (id: string) => Promise<string[]>;
    send: typeof sendFavouriteAlertPush;
    record: typeof recordDeliveredAlerts;
  } = { delivered: deliveredAlerts, send: sendFavouriteAlertPush, record: recordDeliveredAlerts },
): Promise<number> {
  const delivered = await dependencies.delivered(subscription.installationID);
  const seen = new Set([...delivered, ...subscription.deliveredFingerprints]);
  const migrated = alerts.filter(a => a.legacyFingerprint && seen.has(a.legacyFingerprint) && !seen.has(a.fingerprint));
  if (migrated.length) await dependencies.record(subscription.installationID, migrated.map(a => a.fingerprint));
  const eligible = matchingNewAlerts(subscription, alerts, delivered);
  if (!eligible.length) return 0;
  const first = eligible[0];
  const fingerprints = eligible.map(a => a.fingerprint);
  const favourites = { lineCodes: subscription.lineCodes, stationCodes: subscription.stationCodes };
  const batchLabel = eligible.length > 1 ? sharedBatchLabel(eligible, favourites, subscription.locale) : null;
  await dependencies.send({
    pushToken: subscription.pushToken, environment: subscription.environment,
    title: eligible.length === 1
      ? labelledAlertTitle(first, favourites, subscription.locale,
        first.hasExplicitTitle === false && first.title === "Service alert" ? msg("service_alert.default_title", subscription.locale) : first.title)
      : batchLabel
        ? msg("service_alerts.batch_title_labelled", subscription.locale, { label: batchLabel, count: eligible.length })
        : msg("service_alerts.batch_title", subscription.locale, { count: eligible.length }),
    body: eligible.length === 1
      ? first.body
      : msg("service_alerts.batch_body", subscription.locale, { count: eligible.length }),
    alertIDs: eligible.map(a => a.id),
    alertDetail: eligible.length === 1 ? first.detail : undefined,
    collapseID: createHash("sha256").update(fingerprints.slice().sort().join(":")).digest("hex"),
  });
  await dependencies.record(subscription.installationID, fingerprints);
  return eligible.length;
}

/** Reinstalling can leave several installation records for one APNs device. */
export function groupAlertSubscriptions(subscriptions: AlertSubscription[]): AlertSubscription[][] {
  const groups = new Map<string, AlertSubscription[]>();
  for (const subscription of subscriptions.filter(s => s.enabled)) {
    const key = `${subscription.environment}:${subscription.pushToken}`;
    groups.set(key, [...(groups.get(key) ?? []), subscription]);
  }
  return [...groups.values()].map(group => group.sort((a, b) =>
    (b.updatedAt ?? b.revision) - (a.updatedAt ?? a.revision)));
}

/** Run by the external cron; polls even with zero tracked trains. */
export async function runFavouriteAlertPoll(): Promise<{ subscriptions: number; pushed: number; errors: number }> {
  const redis = alertRedis();
  const owner = randomUUID();
  const lock = "favourite-alerts:poll-lock";
  if (!await redis.set(lock, owner, { nx: true, ex: 120 })) return { subscriptions: 0, pushed: 0, errors: 0 };
  try {
    if (!await redis.set("favourite-alerts:poll-cadence", "1", { nx: true, ex: 55 })) return { subscriptions: 0, pushed: 0, errors: 0 };
    const subscriptions = await listAlertSubscriptions();
    if (!subscriptions.length) {
      console.log("[favourite-alerts] subscriptions=0 pushed=0 errors=0");
      return { subscriptions: 0, pushed: 0, errors: 0 };
    }
    const feeds = await fetchFavouriteAlertFeeds();
    const alerts = currentFavouriteAlerts(feeds);
    let pushed = 0;
    let errors = 0;
    const current = (await Promise.all(subscriptions.map(s => getAlertSubscription(s.installationID))))
      .filter((s): s is AlertSubscription => s != null);
    const devices = groupAlertSubscriptions(current);
    for (let offset = 0; offset < devices.length; offset += 8) {
      await Promise.all(devices.slice(offset, offset + 8).map(async group => {
        const subscription = group[0];
        try {
          const count = await deliverSubscriptionAlerts(subscription, alerts, {
            delivered: async () => (await Promise.all(group.map(s => deliveredAlerts(s.installationID)))).flat(),
            send: sendFavouriteAlertPush,
            record: async (_id, fingerprints) => {
              await Promise.all(group.map(s => recordDeliveredAlerts(s.installationID, fingerprints)));
            },
          });
          if (count) pushed += 1;
        } catch (error) {
          if (error instanceof APNsAlertError && error.invalidDeviceToken) {
            errors += 1;
            console.error(`[favourite-alerts] invalid device token environment=${subscription.environment} status=${error.status} reason=${error.reason}`);
            await Promise.all(group.map(s => deleteAlertSubscription(s.installationID, s.revision)));
          } else {
            errors += 1;
            console.error("[favourite-alerts] delivery failed", error instanceof Error ? error.message : "Unknown error");
          }
        }
      }));
    }
    console.log(`[favourite-alerts] subscriptions=${subscriptions.length} pushed=${pushed} errors=${errors}`);
    return { subscriptions: subscriptions.length, pushed, errors };
  } finally {
    await redis.eval("if redis.call('get', KEYS[1]) == ARGV[1] then return redis.call('del', KEYS[1]) else return 0 end", [lock], [owner]);
  }
}
