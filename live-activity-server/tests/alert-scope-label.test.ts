import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseFavouriteAlerts, type AlertSubscription } from "../lib/favourite-alerts.js";
import { deliverSubscriptionAlerts } from "../lib/favourite-alert-poller.js";
import { alertScope, formatScopeLabel, labelledAlertTitle, sharedBatchLabel } from "../lib/alert-scope-label.js";
import { shortStationName } from "../lib/station-names.js";

interface Favourites { lines: string[]; stations: string[] }
interface Fixture {
  shortNames: Record<string, string>;
  single: Array<{ id: string; favourites: Favourites; alert: unknown; expectedTitle: string }>;
  batches: Array<{ id: string; favourites: Favourites; alerts: unknown[]; expectedTitle: string }>;
}
const fixture: Fixture = JSON.parse(readFileSync(
  new URL("../../Go Transit-TrackerTests/TestFixtures/alert_scope_labels.json", import.meta.url), "utf8"));

const parse = (alerts: unknown[]) => parseFavouriteAlerts({ Messages: { Message: alerts } });
const favs = (f: Favourites) => ({ lineCodes: f.lines, stationCodes: f.stations });
const subscription = (f: Favourites, locale?: AlertSubscription["locale"]): AlertSubscription => ({
  installationID: "00000000-0000-0000-0000-000000000009", pushToken: "b".repeat(64), environment: "sandbox",
  lineCodes: f.lines.length ? f.lines : ["LW", "LE", "KI", "MI", "BR", "RH", "ST", "UP"],
  stationCodes: f.stations, enabled: true, deliveredFingerprints: [], revision: 1, ...(locale ? { locale } : {}),
});

test("short station names match the shared fixture", () => {
  for (const [code, name] of Object.entries(fixture.shortNames)) assert.equal(shortStationName(code), name, code);
  assert.equal(shortStationName("00726"), undefined);
});

for (const c of fixture.single) {
  test(`scope label: ${c.id}`, () => {
    const [alert] = parse([c.alert]);
    assert.equal(labelledAlertTitle(alert, favs(c.favourites), "en"), c.expectedTitle);
  });
}

for (const c of fixture.batches) {
  test(`batch label: ${c.id}`, () => {
    const label = sharedBatchLabel(parse(c.alerts), favs(c.favourites), "en");
    const count = c.alerts.length;
    assert.equal(label ? `${label} ${count} service alerts` : `${count} service alerts`, c.expectedTitle);
  });
}

test("labels are localized but names stay untranslated", () => {
  const several = fixture.single.find(c => c.id === "several-with-followed")!;
  const [alert] = parse([several.alert]);
  assert.equal(labelledAlertTitle(alert, favs(several.favourites), "fr-CA"), "[Danforth +4] Nov. 28-29: Service adjustments");
  const bus = fixture.single.find(c => c.id === "bus-routes")!;
  const scope = alertScope(parse([bus.alert])[0], favs(bus.favourites))!;
  assert.equal(formatScopeLabel(scope, "fr-CA"), "[Circuit 41 +1]");
  assert.equal(formatScopeLabel(scope, "zh-Hans"), "[41 路 +1]");
});

test("poller sends labelled single and batch titles and records the same fingerprints", async () => {
  const sent: string[] = [];
  const recorded: string[][] = [];
  const deps = {
    delivered: async () => [] as string[],
    send: async (push: { title: string }) => { sent.push(push.title); },
    record: async (_id: string, fingerprints: string[]) => { recorded.push(fingerprints); },
  };
  const single = fixture.single.find(c => c.id === "single-station-followed")!;
  const singleAlerts = parse([single.alert]);
  await deliverSubscriptionAlerts(subscription(single.favourites), singleAlerts, deps as never);
  assert.equal(sent.at(-1), "[Danforth] Elevator closures");
  assert.deepEqual(recorded.at(-1), singleAlerts.map(a => a.fingerprint));

  for (const batch of fixture.batches) {
    const alerts = parse(batch.alerts);
    await deliverSubscriptionAlerts(subscription(batch.favourites), alerts, deps as never);
    assert.equal(sent.at(-1), batch.expectedTitle, batch.id);
    assert.deepEqual(recorded.at(-1), alerts.map(a => a.fingerprint));
  }
});

test("adding labels does not change fingerprints, so delivered alerts are not resent", async () => {
  const single = fixture.single.find(c => c.id === "single-station-followed")!;
  const [alert] = parse([single.alert]);
  let sends = 0;
  await deliverSubscriptionAlerts(subscription(single.favourites), [alert], {
    delivered: async () => [alert.fingerprint], send: async () => { sends += 1; }, record: async () => {},
  } as never);
  assert.equal(sends, 0);
});

test("parse keeps tagged lines separate from text matches", () => {
  const textOnly = fixture.single.find(c => c.id === "text-only-match")!;
  const [alert] = parse([{ ...(textOnly.alert as object), BodyEnglish: "Lakeshore East hourly train service to Union." }]);
  assert.deepEqual(alert.taggedLineCodes, ["ST"]);
  assert.equal(labelledAlertTitle(alert, favs(textOnly.favourites), "en"), textOnly.expectedTitle);
  assert.ok(alert.lineCodes.includes("LE"), "text match still used for delivery");
  const bus = fixture.single.find(c => c.id === "bus-routes")!;
  assert.deepEqual(parse([bus.alert])[0].routeCodes, ["41", "94"]);
});
