/**
 * Advance notice of planned GO train line closures.
 *
 * GO publishes weekend closures on per-line construction-notice pages weeks or
 * months before they reach the schedule, GTFS or the Metrolinx service-update
 * feeds. Each page is a Next.js page whose `__NEXT_DATA__` holds an accordion:
 * one drawer per event, the heading is the dates ("Saturday and Sunday, Dec. 12
 * and 13") and the body is prose ("No GO train service between Stratford/Kitchener
 * and Guelph Central GO.").
 *
 * Everything here fails soft. A drawer whose dates or wording we don't recognise
 * is skipped (or kept as a generic "service changes" record), a page that no
 * longer has the expected structure keeps that line's last good records, and the
 * whole collector is throttled to a few fetches a day.
 */
import { randomUUID } from "node:crypto";
import { Redis } from "@upstash/redis";
import catalog from "../fixtures/station-catalog.json" with { type: "json" };
import { torontoParts } from "./swift-date.js";

export const NOTICE_BASE = "https://www.gotransit.com/en/the-future-and-go/construction-notices/";
const KEY = "planned-closures:gotransit:v1";
/** About three refreshes a day. Failures retry after two hours, never per request. */
const REFRESH_SECONDS = 8 * 3600;
const RETRY_SECONDS = 2 * 3600;
const MAX_PAGE_BYTES = 4_000_000;

export interface NoticeLine { code: string; name: string; slug: string; paths: string[][] }

/** Ordered from Union outward. Lakeshore West has a Hamilton GO Centre branch off Aldershot. */
export const NOTICE_LINES: NoticeLine[] = [
  { code: "LW", name: "Lakeshore West", slug: "lakeshore-west-construction", paths: [
    ["UN", "EX", "MI", "LO", "PO", "CL", "OA", "BO", "AP", "BU", "AL", "WR", "CF", "SCTH", "NI"],
    ["UN", "EX", "MI", "LO", "PO", "CL", "OA", "BO", "AP", "BU", "AL", "HA"],
  ] },
  { code: "LE", name: "Lakeshore East", slug: "lakeshore-east-construction", paths: [
    ["UN", "DA", "SC", "EG", "GU", "RO", "PIN", "AJ", "WH", "OS"],
  ] },
  { code: "KI", name: "Kitchener", slug: "kitchener-construction", paths: [
    ["UN", "BL", "MD", "WE", "ET", "MA", "BE", "BR", "MO", "GE", "AC", "GL", "KI", "SF"],
  ] },
  { code: "MI", name: "Milton", slug: "milton-construction", paths: [
    ["UN", "KP", "DI", "CO", "ER", "SR", "ME", "LS", "ML"],
  ] },
  { code: "BR", name: "Barrie", slug: "barrie-construction", paths: [
    ["UN", "DW", "RU", "MP", "KC", "AU", "NE", "EA", "BD", "BA", "AD"],
  ] },
  { code: "RH", name: "Richmond Hill", slug: "richmond-hill-construction", paths: [
    ["UN", "OR", "OL", "LA", "RI", "GO", "BM"],
  ] },
  { code: "ST", name: "Stouffville", slug: "stouffville-construction", paths: [
    ["UN", "KE", "AG", "MK", "UI", "CE", "MR", "MJ", "ST", "LI"],
  ] },
];

export type ClosureKind =
  | "closure"      // no trains on the whole line or between two stations
  | "partial"      // trains only run between two stations
  | "reduced"      // trains run on a reduced (e.g. hourly) schedule
  | "evening"      // late-evening trips cancelled
  | "adjustment";  // something is planned but the wording didn't match a known pattern

export interface ClosureStation { code: string | null; name: string }
export interface ClosureSegment {
  from: ClosureStation;
  to: ClosureStation;
  /** Inclusive, ordered from `from` to `to`. Empty when either end didn't match our catalog. */
  stationCodes: string[];
}
export interface PlannedClosure {
  id: string;
  lineCode: string;
  lineName: string;
  kind: ClosureKind;
  /** Civil dates in Toronto, YYYY-MM-DD, inclusive. */
  startDate: string;
  endDate: string;
  heading: string;
  /** Short plain-text summary from the notice (first few sentences). */
  summary: string;
  /** Closed stretches (closure) or the stretch trains still run on (partial / reduced). Empty = whole line. */
  segments: ClosureSegment[];
  direction: "both" | "eastbound" | "westbound" | "northbound" | "southbound";
  noticeURL: string;
  /** Station codes were matched from the notice prose, not from a schedule or GTFS. */
  stationsSource: "text";
}
export interface LineResult { ok: boolean; count: number; skipped: number; checkedAt: string; error?: string }
export interface PlannedClosuresSnapshot {
  version: 1;
  updatedAt: string;
  source: string;
  closures: PlannedClosure[];
  lines: Record<string, LineResult>;
}

// MARK: - Page structure

export interface NoticeDrawer { heading: string; text: string }

/** Pulls the accordion drawers out of the page's `__NEXT_DATA__`. Throws when the page structure changed. */
export function extractDrawers(html: string): NoticeDrawer[] {
  if (html.length > MAX_PAGE_BYTES) throw new Error("Notice page exceeds size limit");
  const match = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
  if (!match) throw new Error("Notice page data missing");
  let data: unknown;
  try { data = JSON.parse(match[1]); } catch { throw new Error("Notice page data unreadable"); }
  const page = (data as { props?: { pageProps?: { content?: { page?: unknown } } } })?.props?.pageProps?.content?.page;
  if (!page) throw new Error("Notice page content missing");
  const drawers: NoticeDrawer[] = [];
  const visit = (node: unknown): void => {
    if (Array.isArray(node)) { node.forEach(visit); return; }
    if (!node || typeof node !== "object") return;
    const record = node as Record<string, unknown>;
    if (typeof record.drawer_heading === "string") {
      drawers.push({ heading: clean(record.drawer_heading), text: richText(record.drawer_content) });
      return;
    }
    Object.values(record).forEach(visit);
  };
  visit(page);
  return drawers;
}

const BLOCK_TYPES = new Set(["p", "li", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote"]);
function richText(node: unknown): string {
  const out: string[] = [];
  const walk = (value: unknown): void => {
    if (Array.isArray(value)) { value.forEach(walk); return; }
    if (!value || typeof value !== "object") return;
    const record = value as Record<string, unknown>;
    if (typeof record.text === "string") { out.push(record.text); return; }
    for (const [key, child] of Object.entries(record)) if (key !== "_metadata" && key !== "attrs") walk(child);
    if (typeof record.type === "string" && BLOCK_TYPES.has(record.type)) out.push("\n");
  };
  walk(node);
  return out.join("").split("\n").map(clean).filter(Boolean).join("\n");
}

const clean = (value: string) => value.replace(/[ ​]/g, " ").replace(/[‘’]/g, "'").replace(/\s+/g, " ").trim();

// MARK: - Dates

const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
const MONTH_WORD = /^(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?$/i;

export interface CivilDay { year: number; month: number; day: number }
const iso = (d: CivilDay) => `${d.year}-${String(d.month).padStart(2, "0")}-${String(d.day).padStart(2, "0")}`;
const ordinal = (d: CivilDay) => Date.UTC(d.year, d.month - 1, d.day) / 86_400_000;
export const torontoToday = (now: Date): CivilDay => { const p = torontoParts(now); return { year: p.year, month: p.month, day: p.day }; };

/**
 * Parses drawer headings such as "Saturday and Sunday, Dec. 12 and 13",
 * "Saturday and Sunday, 8 and 9 May", "Monday and Tuesday, Nov. 30 and Dec. 1",
 * "Friday to Monday, May 21 to 24" or "Kitchener Line Closure – November 14-15, 2026".
 * Returns null for anything else. Without a year, the next occurrence is assumed
 * (dates more than 45 days in the past roll into next year).
 */
export function parseHeadingDates(heading: string, today: CivilDay): { start: string; end: string } | null {
  const tokens = heading.replace(/(\d)(st|nd|rd|th)\b/gi, "$1").split(/[\s,–—-]+/).map(t => t.trim()).filter(Boolean);
  let year: number | null = null;
  const items: ({ month: number } | { day: number })[] = [];
  for (const token of tokens) {
    const monthMatch = token.match(MONTH_WORD);
    if (monthMatch) { items.push({ month: MONTHS.indexOf(monthMatch[1].slice(0, 3).toLowerCase()) + 1 }); continue; }
    if (/^\d{4}$/.test(token)) { year = Number(token); continue; }
    if (/^\d{1,2}$/.test(token)) { items.push({ day: Number(token) }); continue; }
  }
  // Each day takes the closest preceding month; days before the first month take the first month ("8 and 9 May").
  const firstMonth = items.find((i): i is { month: number } => "month" in i)?.month;
  if (!firstMonth) return null;
  let current: number | null = null;
  const days: { month: number; day: number }[] = [];
  for (const item of items) {
    if ("month" in item) { current = item.month; continue; }
    if (item.day < 1 || item.day > 31) return null;
    days.push({ month: current ?? firstMonth, day: item.day });
  }
  if (days.length === 0 || days.length > 4) return null;

  const resolve = (month: number, day: number, y: number): CivilDay | null => {
    const date = new Date(Date.UTC(y, month - 1, day));
    return date.getUTCMonth() === month - 1 ? { year: y, month, day } : null;
  };
  const baseYear = (() => {
    if (year) return year;
    const first = resolve(days[0].month, days[0].day, today.year);
    if (!first) return today.year;
    return ordinal(first) < ordinal(today) - 45 ? today.year + 1 : today.year;
  })();
  const resolved: CivilDay[] = [];
  let y = baseYear;
  for (const { month, day } of days) {
    let date = resolve(month, day, y);
    // Crossing New Year ("Dec. 31 and Jan. 1").
    if (date && resolved.length && ordinal(date) < ordinal(resolved[resolved.length - 1])) { y += 1; date = resolve(month, day, y); }
    if (!date) return null;
    resolved.push(date);
  }
  const start = resolved[0], end = resolved[resolved.length - 1];
  const span = ordinal(end) - ordinal(start);
  if (span < 0 || span > 6) return null;
  if (ordinal(start) - ordinal(today) > 400) return null;
  return { start: iso(start), end: iso(end) };
}

// MARK: - Stations

interface CatalogStation { code: string; name: string; lines: string[] }
const stations = catalog as CatalogStation[];

const normalizeName = (value: string) => clean(value)
  .toLowerCase()
  .replace(/\bst\.\s*/g, "st ")
  .replace(/[.'’]/g, "")
  .replace(/\b(go|station|stations|stn|train|bus terminal)\b/g, " ")
  .replace(/[^a-z0-9 ]/g, " ")
  .replace(/\s+/g, " ")
  .trim();

/** Matches a station name from notice prose to a catalog code, preferring stations on the line. */
export function matchStation(rawName: string, line: NoticeLine): string | null {
  const query = normalizeName(rawName);
  if (!query) return null;
  const onLine = new Set(line.paths.flat());
  const candidates = stations.filter(s => onLine.has(s.code));
  const exact = candidates.filter(s => normalizeName(s.name) === query);
  if (exact.length === 1) return exact[0].code;
  // "Oshawa" → "Durham College Oshawa", "Hamilton" → "Hamilton GO Centre": whole-word containment, unique only.
  const contains = (hay: string, needle: string) => ` ${hay} `.includes(` ${needle} `);
  const loose = candidates.filter(s => { const name = normalizeName(s.name); return contains(name, query) || contains(query, name); });
  return loose.length === 1 ? loose[0].code : null;
}

/** "Stratford/Kitchener" and "Guelph Central GO" → the widest stretch covering every alternative. */
function resolveSegment(fromRaw: string, toRaw: string, line: NoticeLine): ClosureSegment {
  const alternatives = (raw: string) => raw.split(/\s*\/\s*|\s+or\s+/).map(clean).filter(Boolean);
  const fromAlts = alternatives(fromRaw), toAlts = alternatives(toRaw);
  const fromCodes = fromAlts.map(name => matchStation(name, line));
  const toCodes = toAlts.map(name => matchStation(name, line));
  const segment: ClosureSegment = {
    from: { code: null, name: displayName(fromRaw) },
    to: { code: null, name: displayName(toRaw) },
    stationCodes: [],
  };
  if (fromCodes.some(c => !c) || toCodes.some(c => !c)) return segment;
  const ends = [...fromCodes, ...toCodes] as string[];
  const path = line.paths.find(p => ends.every(code => p.includes(code)));
  if (!path) return segment;
  const index = (code: string) => path.indexOf(code);
  const fromIdx = (fromCodes as string[]).map(index), toIdx = (toCodes as string[]).map(index);
  // Keep the notice's orientation: `from` is whichever side the prose names first.
  const forward = Math.min(...fromIdx) <= Math.min(...toIdx);
  const fromIndex = forward ? Math.min(...fromIdx) : Math.max(...fromIdx);
  const toIndex = forward ? Math.max(...toIdx) : Math.min(...toIdx);
  const slice = forward ? path.slice(fromIndex, toIndex + 1) : path.slice(toIndex, fromIndex + 1).reverse();
  if (slice.length < 2) return segment;
  segment.from.code = path[fromIndex];
  segment.to.code = path[toIndex];
  segment.stationCodes = slice;
  return segment;
}

/** "Guelph Central GO" → "Guelph Central"; "Union Station" stays as riders know it. */
const displayName = (raw: string) => clean(raw).replace(/\s+GO( Station| stations?)?$/i, "").replace(/\s+stations$/, "");

// MARK: - Prose

const STATION_NAME = String.raw`[A-Z][A-Za-z.'’]*(?:[ /][A-Z][A-Za-z.'’]*|\s+GO(?:\s+Centre)?)*`;
const PAIR = new RegExp(String.raw`(${STATION_NAME})\s+(?:and|to)\s+(${STATION_NAME})`, "g");

function sentences(text: string): string[] {
  return text.split("\n").flatMap(line => line.split(/(?<=[.!?])\s+(?=[A-Z])/)).map(clean).filter(Boolean);
}

function pairsIn(fragment: string, line: NoticeLine): ClosureSegment[] {
  const out: ClosureSegment[] = [];
  for (const part of fragment.split(/\s+or\s+(?:between\s+)?/)) {
    PAIR.lastIndex = 0;
    const match = PAIR.exec(part.replace(/\s+stations?\b/g, ""));
    if (match) out.push(resolveSegment(match[1], match[2], line));
  }
  return out;
}

function directionIn(sentence: string): PlannedClosure["direction"] {
  const match = sentence.match(/\b(eastbound|westbound|northbound|southbound)\b/i);
  return match ? match[1].toLowerCase() as PlannedClosure["direction"] : "both";
}

/** Classifies one drawer's prose. Never throws on wording; worst case it's a generic "adjustment". */
export function interpretNotice(text: string, line: NoticeLine): Pick<PlannedClosure, "kind" | "segments" | "direction" | "summary"> {
  const all = sentences(text);
  const summary = all.filter(s => !/^more details to follow\.?$/i.test(s)).slice(0, 3).join(" ").slice(0, 400);
  const lineWords = line.name.toLowerCase();

  for (const sentence of all) {
    const between = sentence.match(/\bno GO train service between (.+?)\.?$/i);
    if (between) {
      const segments = pairsIn(between[1], line);
      if (segments.length) return { kind: "closure", segments, direction: directionIn(sentence), summary };
    }
    const whole = sentence.match(/\bno GO train service(?:\s+on\s+(?:the\s+)?(.+?))?\s*\.?$/i);
    if (whole && (!whole[1] || whole[1].toLowerCase().replace(/\s+line$/, "").includes(lineWords))) {
      return { kind: "closure", segments: [], direction: directionIn(sentence), summary };
    }
  }
  for (const sentence of all) {
    const hourly = sentence.match(/\b(?:hourly|reduced)\b.*?\bbetween (.+?)\.?$/i);
    if (hourly) return { kind: "reduced", segments: pairsIn(hourly[1], line), direction: directionIn(sentence), summary };
  }
  for (const sentence of all) {
    if (/\blast trains?\b.*\bwill not run\b/i.test(sentence)) return { kind: "evening", segments: [], direction: "both", summary };
  }
  for (const sentence of all) {
    const running = sentence.match(/^(?:GO )?trains will (?:only )?run between (.+?)\.?$/i);
    if (running) {
      const segments = pairsIn(running[1], line);
      if (segments.length) return { kind: "partial", segments, direction: directionIn(sentence), summary };
    }
  }
  return { kind: "adjustment", segments: [], direction: "both", summary };
}

// MARK: - Page → records

export interface ParsedNoticePage { closures: PlannedClosure[]; drawers: number; skipped: number }

/**
 * Parses one line's construction page. Past events are dropped. Drawers whose
 * headings aren't dates (e.g. a recap with no date) are skipped and counted.
 */
export function parseNoticePage(html: string, line: NoticeLine, now = new Date()): ParsedNoticePage {
  const drawers = extractDrawers(html);
  const today = torontoToday(now);
  const todayISO = iso(today);
  const noticeURL = NOTICE_BASE + line.slug;
  const closures: PlannedClosure[] = [];
  let skipped = 0;
  for (const drawer of drawers) {
    const dates = parseHeadingDates(drawer.heading, today);
    if (!dates) { skipped += 1; continue; }
    if (dates.end < todayISO) continue;
    // Recaps of finished work ("We closed … the weekend of …") are not notices.
    if (/^\s*we closed\b/i.test(drawer.text)) continue;
    const meaning = interpretNotice(drawer.text, line);
    const id = `go-closure-${line.code}-${dates.start.replace(/-/g, "")}`;
    const duplicates = closures.filter(c => c.id === id || c.id.startsWith(`${id}-`)).length;
    closures.push({
      id: duplicates ? `${id}-${duplicates + 1}` : id,
      lineCode: line.code,
      lineName: line.name,
      kind: meaning.kind,
      startDate: dates.start,
      endDate: dates.end,
      heading: drawer.heading,
      summary: meaning.summary,
      segments: meaning.segments,
      direction: meaning.direction,
      noticeURL,
      stationsSource: "text",
    });
  }
  // Drawers exist but none have readable dates: the page wording changed. Let the caller keep the last good data.
  if (drawers.length > 0 && skipped === drawers.length) throw new Error("Notice dates unreadable");
  return { closures, drawers: drawers.length, skipped };
}

/** Drops events that have ended and sorts by start date, then line. */
export function upcomingClosures(closures: PlannedClosure[], now = new Date()): PlannedClosure[] {
  const today = iso(torontoToday(now));
  return closures
    .filter(c => c.endDate >= today)
    .sort((a, b) => a.startDate.localeCompare(b.startDate) || a.lineCode.localeCompare(b.lineCode));
}

// MARK: - Collection (cron) and read (API)

function store() {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  if (!url || !token) throw new Error("Closure cache unavailable");
  return new Redis({ url, token });
}

async function fetchPage(url: string): Promise<string> {
  const response = await fetch(url, {
    headers: { Accept: "text/html", "User-Agent": "GOTransitWatch/1.0 (+https://gotransitwatch.ca)" },
    signal: AbortSignal.timeout(12_000),
    redirect: "error",
  });
  if (!response.ok) throw new Error(`Notice page HTTP ${response.status}`);
  if (!response.headers.get("content-type")?.includes("text/html")) throw new Error("Notice page is not HTML");
  const reader = response.body?.getReader();
  if (!reader) throw new Error("Notice page empty");
  const chunks: Uint8Array[] = [];
  let length = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      length += value.length;
      if (length > MAX_PAGE_BYTES) throw new Error("Notice page exceeds size limit");
      chunks.push(value);
    }
  } finally { await reader.cancel(); }
  return Buffer.concat(chunks).toString("utf8");
}

/**
 * Merges freshly parsed lines with the previous snapshot: a line that failed
 * keeps its last good records, so one changed page never blanks the others.
 */
export function mergeSnapshot(
  previous: PlannedClosuresSnapshot | null,
  results: { line: NoticeLine; parsed?: ParsedNoticePage; error?: string }[],
  now = new Date(),
): PlannedClosuresSnapshot {
  const checkedAt = now.toISOString();
  const closures: PlannedClosure[] = [];
  const lines: Record<string, LineResult> = {};
  for (const { line, parsed, error } of results) {
    if (parsed) {
      closures.push(...parsed.closures);
      lines[line.code] = { ok: true, count: parsed.closures.length, skipped: parsed.skipped, checkedAt };
    } else {
      const kept = previous?.closures.filter(c => c.lineCode === line.code) ?? [];
      closures.push(...kept);
      lines[line.code] = { ok: false, count: kept.length, skipped: 0, checkedAt, error: error ?? "Unknown error" };
    }
  }
  return { version: 1, updatedAt: checkedAt, source: NOTICE_BASE, closures: upcomingClosures(closures, now), lines };
}

/** Called from the minute cron; a shared cadence key and lock mean gotransit.com sees ~3 visits a day. */
export async function collectPlannedClosures(now = new Date()): Promise<void> {
  const client = store(), owner = randomUUID();
  if (await client.exists(`${KEY}:cadence`) || !await client.set(`${KEY}:lock`, owner, { nx: true, ex: 120 })) return;
  try {
    const previous = await client.get<PlannedClosuresSnapshot>(KEY);
    const results: { line: NoticeLine; parsed?: ParsedNoticePage; error?: string }[] = [];
    for (const line of NOTICE_LINES) {
      try {
        results.push({ line, parsed: parseNoticePage(await fetchPage(NOTICE_BASE + line.slug), line, now) });
      } catch (error) {
        results.push({ line, error: error instanceof Error ? error.message : "Unknown error" });
      }
      await new Promise(resolve => setTimeout(resolve, 500));
    }
    const snapshot = mergeSnapshot(previous, results, now);
    await client.set(KEY, snapshot, { ex: 14 * 86_400 });
    const failed = results.filter(r => r.error);
    await client.set(`${KEY}:cadence`, "1", { ex: failed.length === results.length ? RETRY_SECONDS : REFRESH_SECONDS });
    console.log(`[planned-closures] closures=${snapshot.closures.length} failedLines=${failed.map(r => `${r.line.code}:${r.error}`).join(",") || "none"}`);
  } catch (error) {
    await client.set(`${KEY}:cadence`, "1", { ex: RETRY_SECONDS });
    throw error;
  } finally {
    await client.eval("if redis.call('get',KEYS[1]) == ARGV[1] then return redis.call('del',KEYS[1]) else return 0 end", [`${KEY}:lock`], [owner]);
  }
}

export async function readPlannedClosures(): Promise<PlannedClosuresSnapshot | null> {
  try { return await store().get<PlannedClosuresSnapshot>(KEY); } catch { return null; }
}
