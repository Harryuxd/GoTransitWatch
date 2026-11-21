import assert from "node:assert/strict";
import test from "node:test";
import { MESSAGES, SUPPORTED_LOCALES, msg, normalizeLocale, type MessageKey } from "../lib/i18n/index.js";
import { attentionUpdate } from "../lib/attention-policy.js";
import { scheduledStartAlert } from "../lib/scheduled-start-runner.js";
import { deliverSubscriptionAlerts } from "../lib/favourite-alert-poller.js";
import { validateSubscription } from "../lib/favourite-alerts.js";
import { statusKeyFromLabel } from "../lib/trip-updater.js";
import type { ContentState, TripReminderPayload } from "../lib/types.js";

const PROTECTED = ["PRESTO", "GO Transit"];
const placeholders = (s: string) => [...s.matchAll(/\{(\w+)\}/g)].map(m => m[1]).sort().join(",");

test("every message key has all 7 locales, matching placeholders, protected terms, and fits push limits", () => {
  for (const [key, entry] of Object.entries(MESSAGES) as [MessageKey, Record<string, string>][]) {
    const enPh = placeholders(entry.en);
    const enProt = PROTECTED.filter(p => entry.en.includes(p));
    for (const loc of SUPPORTED_LOCALES) {
      assert.ok(entry[loc], `${key} missing ${loc}`);
      assert.equal(placeholders(entry[loc]), enPh, `${key} [${loc}] placeholder mismatch`);
      for (const p of enProt) assert.ok(entry[loc].includes(p), `${key} [${loc}] dropped ${p}`);
      const rendered = msg(key, loc, { line: "Lakeshore West", from: "Union Station", to: "Aldershot GO", station: "Union Station", platform: "Platform 12", minutes: 15, time: "5:30 PM", count: 4 });
      if (key.endsWith(".title")) assert.ok(Array.from(rendered).length <= 60, `${key} [${loc}] title > 60 chars: ${rendered}`);
      assert.ok(Buffer.byteLength(rendered, "utf8") < 1024, `${key} [${loc}] too large`);
    }
  }
});

test("normalizeLocale maps regional variants and falls back to en", () => {
  assert.equal(normalizeLocale("fr-CA"), "fr-CA");
  assert.equal(normalizeLocale("fr_FR"), "fr-CA");
  assert.equal(normalizeLocale("zh-Hant-HK"), "zh-Hant");
  assert.equal(normalizeLocale("zh-CN"), "zh-Hans");
  assert.equal(normalizeLocale("pa-IN"), "pa");
  assert.equal(normalizeLocale("es-419"), "es-MX");
  assert.equal(normalizeLocale("hi-IN"), "hi");
  assert.equal(normalizeLocale("de-DE"), "en");
  assert.equal(normalizeLocale(undefined), "en");
});

test("statusKeyFromLabel maps English wire labels", () => {
  assert.equal(statusKeyFromLabel("On Time"), "onTime");
  assert.equal(statusKeyFromLabel("Delayed"), "delayed");
  assert.equal(statusKeyFromLabel("Cancelled"), "cancelled");
  assert.equal(statusKeyFromLabel("Boarding"), "boarding");
  assert.equal(statusKeyFromLabel("Departed"), "departed");
  assert.equal(statusKeyFromLabel("Arrived"), "arrived");
  assert.equal(statusKeyFromLabel("Live tracking unavailable"), "trackingUnavailable");
});

const payload: TripReminderPayload = {
  id: "t1", routeLabel: "UN → BR", fromCode: "UN", toCode: "BR",
  fromName: "Union Station", toName: "Brampton GO",
  departureDate: 1000, arrivalDate: 3000, lineName: "Kitchener", lineCode: "KI",
  tripNumber: "1234", platformText: "5", statusLabel: "On Time", statusDetail: null,
  mode: "train", stopCodes: ["UN", "BL", "BR"],
};
const baseState: ContentState = {
  kind: "tracking", routeLabel: "UN → BR", departureDate: 1000, arrivalDate: 3000,
  lineName: "Kitchener", lineCode: "KI", statusLabel: "On Time", statusDetail: null, statusKey: "onTime",
  fromPlatformText: "5", toPlatformText: null, stopPlatforms: {}, isInMotion: false,
  atStationCode: null, atStationName: null, prevStopCode: null, nextStopCode: null,
  stopCodes: ["UN", "BL", "BR"], lastPassedIndex: -1,
  trainLatitude: null, trainLongitude: null, trainDistanceToOriginKm: null,
};

test("attentionUpdate renders localized alerts and respects statusKey and I18N_PUSH_ENABLED", () => {
  const delayed: ContentState = { ...baseState, statusLabel: "En retard", statusKey: "delayed", statusDetail: "+8m", arrivalDate: 3480 };
  const fr = attentionUpdate(baseState, delayed, payload, {}, 900, undefined, false, "fr-CA");
  assert.equal(fr.alert?.title, "Retard de 8 min");
  assert.equal(fr.alert?.body, "Union Station vers Brampton GO");

  const pa = attentionUpdate(baseState, { ...baseState, fromPlatformText: "9" }, payload, { platform: "5" }, 900, undefined, false, "pa");
  assert.equal(pa.alert?.title, "ਪਲੇਟਫਾਰਮ ਬਦਲਿਆ: 9");
  assert.equal(pa.alert?.body, "Union Station ਤੋਂ Brampton GO");

  const arrived: ContentState = { ...baseState, statusLabel: "Arrived", statusKey: "arrived", lastPassedIndex: 2 };
  const es = attentionUpdate(baseState, arrived, payload, {}, 3000, undefined, false, "es-MX");
  assert.match(es.alert?.body ?? "", /PRESTO/);

  process.env.I18N_PUSH_ENABLED = "false";
  try {
    const off = attentionUpdate(baseState, delayed, payload, {}, 900, undefined, false, "fr-CA");
    assert.equal(off.alert?.title, "Delayed 8m");
  } finally {
    delete process.env.I18N_PUSH_ENABLED;
  }
});

test("scheduledStartAlert and favourite alert batches localize while keeping GO body verbatim", async () => {
  const s = scheduledStartAlert({ payload, locale: "fr-CA" });
  assert.equal(s.title, "Votre trajet Kitchener approche");
  assert.match(s.body, /^Union Station → Brampton GO\./);

  const sub = validateSubscription({
    installationID: "00000000-0000-0000-0000-000000000009",
    pushToken: "a".repeat(64), environment: "sandbox", enabled: true,
    lineCodes: ["KI"], stationCodes: [], deliveredFingerprints: [], revision: 1, locale: "hi",
  });
  assert.equal(sub.locale, "hi");
  const sent: { title: string; body: string }[] = [];
  await deliverSubscriptionAlerts(sub, [
    { id: "1", fingerprint: "f1", title: "Service alert", hasExplicitTitle: false, body: "GO authored English body.", lineCodes: ["KI"], stationCodes: [] },
  ], { delivered: async () => [], send: async p => { sent.push({ title: p.title, body: p.body }); }, record: async () => {} });
  assert.equal(sent[0].title, "सेवा अलर्ट");
  assert.equal(sent[0].body, "GO authored English body.");
});
