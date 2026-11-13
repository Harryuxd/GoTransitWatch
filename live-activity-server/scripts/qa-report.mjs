#!/usr/bin/env node
// Prints the shadow-QA report. Usage:
//   CRON_SECRET=… node scripts/qa-report.mjs [--day 2026-11-12] [--trip 3760] [--json] [--url https://…]
const args = process.argv.slice(2);
const flag = (name) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? args[i + 1] : undefined;
};
const base = (flag("url") ?? process.env.QA_REPORT_URL ?? "https://go-tracker-live-activity.vercel.app").replace(/\/$/, "");
const secret = process.env.CRON_SECRET?.trim();
if (!secret) {
  console.error("Set CRON_SECRET (same value as the server's cron secret).");
  process.exit(1);
}
const query = new URLSearchParams();
if (flag("day")) query.set("day", flag("day"));
if (flag("trip")) query.set("trip", flag("trip"));

const response = await fetch(`${base}/api/qa/report?${query}`, { headers: { Authorization: `Bearer ${secret}` } });
const body = await response.json().catch(() => ({}));
if (!response.ok) {
  console.error(`HTTP ${response.status}: ${body.error ?? "request failed"}`);
  process.exit(1);
}
if (args.includes("--json")) {
  console.log(JSON.stringify(body, null, 2));
  process.exit(0);
}

const time = (iso) => iso
  ? new Intl.DateTimeFormat("en-CA", { timeZone: "America/Toronto", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).format(new Date(iso))
  : "—";
const pad = (value, width) => String(value ?? "").slice(0, width).padEnd(width);
const mark = { pass: "✓ pass", warn: "! warn", fail: "✗ FAIL", inconclusive: "? n/a" };

const s = body.summary;
console.log(`Shadow QA ${body.day}${s.final ? " (final)" : " (in progress)"}`);
console.log(`${s.verdicts.pass} pass · ${s.verdicts.warn} warn · ${s.verdicts.fail} fail · ${s.verdicts.inconclusive} inconclusive · ${s.planned} planned · ${s.skipped} skipped`);
if (s.alerts?.trips) console.log(`Notifications on ${s.alerts.trips} trip(s): ${s.alerts.total} would have sent ${JSON.stringify(s.alerts.byKind)}`);
if (body.missing?.length) console.log(`Timetables missing: ${body.missing.join(", ")}`);
for (const [rule, count] of Object.entries(s.rules)) console.log(`  ${pad(rule, 22)} ${count.fail} fail  ${count.warn} warn`);
console.log("");
console.log(`${pad("Result", 8)} ${pad("Trip", 8)} ${pad("Line", 6)} ${pad("Route", 18)} ${pad("Dep", 5)} ${pad("Arr", 5)} ${pad("Status", 9)} ${pad("Ticks", 5)} Findings`);
for (const trip of body.trips) {
  const verdict = trip.verdict ? mark[trip.verdict] + (trip.provisional ? "*" : "") : "";
  const rules = [...new Set(trip.findings.filter((f) => f.severity !== "info").map((f) => f.rule))].join(", ");
  console.log(`${pad(verdict, 8)} ${pad(trip.tripNumber, 8)} ${pad(`${trip.lineCode} ${trip.direction}`, 6)} ${pad(`${trip.from} → ${trip.to}`, 18)} ${pad(time(trip.departure), 5)} ${pad(time(trip.arrival), 5)} ${pad(trip.status, 9)} ${pad(trip.ticks, 5)} ${rules}`);
}

const flagged = body.trips.filter((t) => t.findings.some((f) => f.severity !== "info"));
if (flagged.length) console.log("\nFindings");
for (const trip of flagged) {
  console.log(`\n#${trip.tripNumber} ${trip.lineCode} ${trip.direction} ${trip.from} → ${trip.to} (${time(trip.departure)})`);
  for (const f of trip.findings.filter((f) => f.severity !== "info")) console.log(`  [${f.severity}] ${time(f.at)} ${f.rule}: ${f.message}`);
}

for (const trip of body.trips.filter((t) => t.timeline)) {
  console.log(`\nTimeline #${trip.tripNumber}`);
  console.log(`${pad("Time", 5)} ${pad("Status", 14)} ${pad("Dep", 5)} ${pad("Arr", 5)} ${pad("Platform", 16)} ${pad("Next", 5)} ${pad("Phase", 8)} Push  GO glance (at/prev/next, delay)  NextService  Union`);
  for (const t of trip.timeline) {
    const g = t.glance ? `${t.glance.at ?? "-"}/${t.glance.prev ?? "-"}/${t.glance.next ?? "-"} ${t.glance.delay ?? ""}s${t.glance.moving ? " moving" : ""}` : "—";
    const ns = t.ns ? `${t.ns.computed ? time(new Date((t.ns.computed + 978307200) * 1000).toISOString()) : "—"}${t.ns.actual ? ` P${t.ns.actual}` : ""}` : "—";
    console.log(`${pad(time(t.t), 5)} ${pad(`${t.status}${t.detail ? ` ${t.detail}` : ""}`, 14)} ${pad(time(t.dep), 5)} ${pad(time(t.arr), 5)} ${pad(t.platform ?? "—", 16)} ${pad(t.nextStop ?? "—", 5)} ${pad(t.ended ? "ended" : t.phase, 8)} ${pad(t.push ? "yes" : "", 5)} ${pad(g, 31)} ${pad(ns, 12)} ${t.union ?? ""}`);
    for (const a of t.alerts ?? []) console.log(`      ↳ ${a.kind}${a.quiet ? " (quiet)" : ""}: ${a.title} — ${a.body}`);
  }
}
