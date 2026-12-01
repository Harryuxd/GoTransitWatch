// Daily Live Activity usage from the production push server.
// Usage: LIVE_ACTIVITY_PUSH_SECRET=... node scripts/la-stats.mjs [days]
const secret = process.env.LIVE_ACTIVITY_PUSH_SECRET;
if (!secret) { console.error("Set LIVE_ACTIVITY_PUSH_SECRET (the app's shared secret)."); process.exit(1); }
const days = Number(process.argv[2] ?? 30);
const base = process.env.PUSH_HOST ?? "https://go-tracker-live-activity.vercel.app";
const res = await fetch(`${base}/api/sessions?days=${days}`, { headers: { Authorization: `Bearer ${secret}` } });
if (!res.ok) { console.error(`HTTP ${res.status}`); process.exit(1); }
const { days: rows } = await res.json();
console.log("day         started  train  bus  ended  devices  pushes");
for (const r of rows) console.log(`${r.day}  ${String(r.started).padStart(7)}  ${String(r.startedTrain).padStart(5)}  ${String(r.startedBus).padStart(3)}  ${String(r.ended).padStart(5)}  ${String(r.devices).padStart(7)}  ${String(r.pushes).padStart(6)}`);
