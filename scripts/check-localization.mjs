#!/usr/bin/env node
// Validate .xcstrings catalogs: completeness, format specifiers, protected terms, state counts.
// Optionally export per-locale review sheets under docs/localization/review/.
//
// Usage: node scripts/check-localization.mjs [--export-review] [--import-review] [--allow-missing]

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const CATALOGS = [
  "Go Transit-Tracker/Resources/Localizable.xcstrings",
  "GoTransitTrackerWidgets/Localizable.xcstrings",
  "Go Transit-Tracker/Resources/InfoPlist.xcstrings",
];
const LOCALES = ["fr-CA", "zh-Hans", "zh-Hant", "pa", "es-MX", "hi"];
const PROTECTED = ["GO transit watch", "GO Transit", "Metrolinx", "PRESTO", "UP Express", "VIA Rail"];
const REVIEW_DIR = path.join(ROOT, "docs", "localization", "review");

const args = new Set(process.argv.slice(2));
const EXPORT = args.has("--export-review");
const IMPORT = args.has("--import-review");
const ALLOW_MISSING = args.has("--allow-missing");

function specifiers(str) {
  const m = [...String(str).matchAll(/%(?:(\d+)\$)?(?:[@dDuUxXoOfeEgGcCsSpaA]|ll?[dDuUxXoO]|z[dDuUxXoO]|\.\d+f)/g)];
  if (!m.length) return [];
  return m.map((x, i) => `${x[1] || i + 1}:${x[0].replace(/^%\d+\$/, "%")}`).sort();
}

function collectStrings(node, out = []) {
  if (!node || typeof node !== "object") return out;
  if (node.stringUnit && typeof node.stringUnit.value === "string") out.push(node.stringUnit);
  if (node.variations) for (const v of Object.values(node.variations)) for (const c of Object.values(v)) collectStrings(c, out);
  if (node.substitutions) for (const s of Object.values(node.substitutions)) collectStrings(s, out);
  return out;
}

const esc = (s) => JSON.stringify(String(s ?? ""));

function importReviews() {
  if (!fs.existsSync(REVIEW_DIR)) return;
  const loaded = new Map(CATALOGS.map((c) => [c, JSON.parse(fs.readFileSync(path.join(ROOT, c), "utf8"))]));
  for (const loc of LOCALES) {
    const f = path.join(REVIEW_DIR, `${loc}.md`);
    if (!fs.existsSync(f)) continue;
    for (const line of fs.readFileSync(f, "utf8").split("\n")) {
      const m = line.match(/^\|\s*\[x\]\s*\|\s*`([^`]+)`\s*\|\s*(.+?)\s*\|\s*(.+?)\s*\|\s*(.*?)\s*\|$/i);
      if (!m) continue;
      const [, cat, keyRaw, valRaw] = m;
      const d = loaded.get(cat);
      const key = JSON.parse(keyRaw);
      const val = JSON.parse(valRaw);
      const unit = d?.strings?.[key]?.localizations?.[loc]?.stringUnit;
      if (unit) {
        unit.value = val;
        unit.state = "translated";
      }
    }
  }
  for (const [c, d] of loaded) fs.writeFileSync(path.join(ROOT, c), JSON.stringify(d, null, 2) + "\n");
}

if (IMPORT) importReviews();

let totalMissing = 0;
let totalSpecErr = 0;
let totalProtErr = 0;
const reviewRows = Object.fromEntries(LOCALES.map((l) => [l, []]));

for (const rel of CATALOGS) {
  const data = JSON.parse(fs.readFileSync(path.join(ROOT, rel), "utf8"));
  const strings = data.strings || {};
  const missingByLoc = Object.fromEntries(LOCALES.map((l) => [l, 0]));
  const states = {};
  let translatable = 0;

  for (const [key, entry] of Object.entries(strings)) {
    if (entry.shouldTranslate === false) continue;
    translatable++;
    const srcSpecs = specifiers(key);
    const srcProt = PROTECTED.filter((p) => key.includes(p));
    const locs = entry.localizations || {};

    for (const loc of LOCALES) {
      const units = collectStrings(locs[loc]);
      if (!units.length) {
        missingByLoc[loc]++;
        totalMissing++;
        continue;
      }
      for (const u of units) {
        states[u.state || "unknown"] = (states[u.state || "unknown"] || 0) + 1;
        const got = specifiers(u.value);
        if (srcSpecs.join(",") !== got.join(",")) {
          totalSpecErr++;
          console.error(`  [spec] ${rel} [${loc}] ${esc(key)} -> ${esc(u.value)} (expected ${srcSpecs}, got ${got})`);
        }
        for (const p of srcProt) {
          if (!u.value.includes(p)) {
            totalProtErr++;
            console.error(`  [protected "${p}"] ${rel} [${loc}] ${esc(key)} -> ${esc(u.value)}`);
          }
        }
        if (u.state === "needs_review") {
          reviewRows[loc].push({ cat: rel, key, value: u.value, comment: entry.comment || "" });
        }
      }
    }
  }
  console.log(`${rel}: ${translatable}/${Object.keys(strings).length} translatable | missing ${JSON.stringify(missingByLoc)} | states ${JSON.stringify(states)}`);
}

if (EXPORT) {
  fs.mkdirSync(REVIEW_DIR, { recursive: true });
  for (const loc of LOCALES) {
    const rows = reviewRows[loc];
    const lines = [
      `# Translation review — ${loc}`,
      "",
      "Mark `[x]` in the first column when approved (you may also edit the translation in column 4), then run `node scripts/check-localization.mjs --import-review`.",
      "",
      `Pending review: ${rows.length}`,
      "",
      "| Approve | Catalog | Source (en) | Translation | Comment |",
      "|---|---|---|---|---|",
      ...rows.map((r) => `| [ ] | \`${r.cat}\` | ${esc(r.key)} | ${esc(r.value)} | ${r.comment.replace(/\|/g, "\\|").replace(/\n/g, " ")} |`),
      "",
    ];
    fs.writeFileSync(path.join(REVIEW_DIR, `${loc}.md`), lines.join("\n"));
  }
  console.log(`Exported review sheets to ${ path.relative(ROOT, REVIEW_DIR) }/`);
}

if (totalSpecErr || totalProtErr || (totalMissing && !ALLOW_MISSING)) {
  console.error(`Localization check FAILED: missing=${totalMissing} specErrors=${totalSpecErr} protectedErrors=${totalProtErr}`);
  process.exit(1);
}
console.log("Localization check: OK");
