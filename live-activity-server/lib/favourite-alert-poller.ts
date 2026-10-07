import { createHash, randomUUID } from "node:crypto";
import { APNsAlertError, sendFavouriteAlertPush } from "./apns.js";
import { fetchFavouriteAlertFeeds } from "./go-transit.js";
import { matchingNewAlerts, parseFavouriteAlerts, type AlertSubscription, type FavouriteAlert } from "./favourite-alerts.js";
import { alertRedis, listAlertSubscriptions, getAlertSubscription, deleteAlertSubscription, deliveredAlerts, recordDeliveredAlerts } from "./alert-subscription-store.js";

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
  const eligible = matchingNewAlerts(subscription, alerts, await dependencies.delivered(subscription.installationID));
  if (!eligible.length) return 0;
  const first = eligible[0];
  const fingerprints = eligible.map(a => a.fingerprint);
  await dependencies.send({
    pushToken: subscription.pushToken, environment: subscription.environment,
    title: eligible.length === 1 ? first.title : `${eligible.length} service alerts`,
    body: eligible.length === 1 ? first.body : `There are ${eligible.length} alerts on your favourited lines and stations — check for delays.`,
    alertIDs: eligible.map(a => a.id),
    collapseID: createHash("sha256").update(fingerprints.slice().sort().join(":")).digest("hex"),
  });
  await dependencies.record(subscription.installationID, fingerprints);
  return eligible.length;
}

/** Shared by Fly and external cron; polls even with zero tracked trains. */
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
    const alerts = [...new Map(feeds.flatMap(parseFavouriteAlerts).map(a => [a.fingerprint, a])).values()];
    let pushed = 0;
    let errors = 0;
    for (let offset = 0; offset < subscriptions.length; offset += 8) {
      await Promise.all(subscriptions.slice(offset, offset + 8).map(async subscription => {
        try {
          const current = await getAlertSubscription(subscription.installationID);
          if (!current?.enabled) return;
          subscription = current;
          const count = await deliverSubscriptionAlerts(subscription, alerts);
          if (count) pushed += 1;
        } catch (error) {
          if (error instanceof APNsAlertError && error.invalidDeviceToken) {
            errors += 1;
            console.error(`[favourite-alerts] invalid device token environment=${subscription.environment} status=${error.status} reason=${error.reason}`);
            await deleteAlertSubscription(subscription.installationID, subscription.revision);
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
