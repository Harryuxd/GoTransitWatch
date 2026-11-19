import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  NOTICE_LINES,
  extractDrawers,
  interpretNotice,
  matchStation,
  mergeSnapshot,
  parseHeadingDates,
  parseNoticePage,
  type PlannedClosuresSnapshot,
} from "../lib/planned-closures.js";

const kitchenerHTML = readFileSync(new URL("../fixtures/closures/kitchener-construction.html", import.meta.url), "utf8");
const line = (code: string) => NOTICE_LINES.find(l => l.code === code)!;
// The fixture was saved on 2026-11-18 (Toronto).
const savedAt = new Date("2026-11-18T17:00:00Z");
const today = { year: 2026, month: 11, day: 18 };

/** A minimal page in the same shape as gotransit.com's Next.js payload. */
function page(drawers: { heading: string; paragraphs: string[] }[]): string {
  const data = { props: { pageProps: { content: { page: [{ detail_page_standard_modular_blocks: [{ accordion: { accordion_content: drawers.map(d => ({
    drawer: { drawer_heading: d.heading, drawer_content: [{ rich_text_editor: { json_rte: { type: "doc", children: d.paragraphs.map(p => ({ type: "p", children: [{ text: p }] })) } } }] },
  })) } }] }] } } } };
  return `<html><body><script id="__NEXT_DATA__" type="application/json">${JSON.stringify(data)}</script></body></html>`;
}

test("Kitchener page: Dec 12–13 closure between Stratford/Kitchener and Guelph Central", () => {
  const { closures, skipped } = parseNoticePage(kitchenerHTML, line("KI"), savedAt);
  assert.equal(skipped, 0);
  const dec = closures.find(c => c.startDate === "2026-12-12");
  assert.ok(dec, "Dec 12 closure present");
  assert.deepEqual(
    { id: dec.id, line: dec.lineCode, kind: dec.kind, start: dec.startDate, end: dec.endDate, direction: dec.direction, source: dec.stationsSource, url: dec.noticeURL },
    { id: "go-closure-KI-20261212", line: "KI", kind: "closure", start: "2026-12-12", end: "2026-12-13", direction: "both", source: "text", url: "https://www.gotransit.com/en/the-future-and-go/construction-notices/kitchener-construction" },
  );
  assert.equal(dec.segments.length, 1);
  assert.deepEqual(dec.segments[0].from, { code: "SF", name: "Stratford/Kitchener" });
  assert.deepEqual(dec.segments[0].to, { code: "GL", name: "Guelph Central" });
  assert.deepEqual(dec.segments[0].stationCodes, ["SF", "KI", "GL"]);
  assert.match(dec.summary, /No GO train service between Stratford\/Kitchener and Guelph Central GO\./);
  assert.doesNotMatch(dec.summary, /More details to follow/);
});

test("Kitchener page: every upcoming weekend, past recap dropped", () => {
  const { closures } = parseNoticePage(kitchenerHTML, line("KI"), savedAt);
  assert.deepEqual(closures.map(c => [c.startDate, c.endDate, c.kind]), [
    ["2026-12-12", "2026-12-13", "closure"],
    ["2027-02-06", "2027-02-07", "closure"],
    ["2027-02-27", "2027-02-28", "reduced"],
    ["2027-04-17", "2027-04-18", "closure"],
    ["2027-04-24", "2027-04-25", "closure"],
    ["2027-05-08", "2027-05-09", "closure"], // "Saturday and Sunday, 8 and 9 May"
  ]);
  const feb = closures[1];
  assert.deepEqual(feb.segments[0].stationCodes, ["SF", "KI", "GL", "AC", "GE", "MO", "BR", "BE", "MA", "ET", "WE", "MD", "BL", "UN"]);
  const april = closures[3];
  assert.deepEqual(april.segments.map(s => [s.from.code, s.to.code]), [["SF", "MO"], ["BL", "UN"]]);
  assert.deepEqual(closures[2].segments.map(s => [s.from.code, s.to.code]), [["MO", "MD"]]);
});

test("heading dates: wording seen across GO line pages", () => {
  const cases: [string, string, string][] = [
    ["Saturday and Sunday, Dec. 12 and 13", "2026-12-12", "2026-12-13"],
    ["Saturday and Sunday, 8 and 9 May", "2027-05-08", "2027-05-09"],
    ["Saturday, Jan. 30", "2027-01-30", "2027-01-30"],
    ["Friday and Saturday,  Dec. 11 and 12", "2026-12-11", "2026-12-12"],
    ["Monday and Tuesday, Nov. 30 and Dec. 1", "2026-11-30", "2026-12-01"],
    ["Friday and Saturday, Jan. 1 and 2", "2027-01-01", "2027-01-02"],
    ["Thursday and Friday, Dec. 31 and Jan. 1", "2026-12-31", "2027-01-01"],
    ["Friday to Monday, May 21 to 24", "2027-05-21", "2027-05-24"],
    ["Kitchener Line Closure – November 14-15, 2026", "2026-11-14", "2026-11-15"],
    ["Saturday and Sunday, March 6 and 7", "2027-03-06", "2027-03-07"],
  ];
  for (const [heading, start, end] of cases) assert.deepEqual(parseHeadingDates(heading, today), { start, end }, heading);
  for (const heading of ["Upcoming work", "Saturday and Sunday, Feb. 30 and 31", "Spring 2027", "Dec. 1 to Dec. 20"]) {
    assert.equal(parseHeadingDates(heading, today), null, heading);
  }
});

test("prose: closures, whole-line, partial, hourly and evening notices", () => {
  const LE = line("LE"), ST = line("ST"), LW = line("LW"), BR = line("BR");
  const pickering = interpretNotice("GO trains will run between Durham College Oshawa GO and Pickering GO.\nNo GO train service between Pickering GO and Union Station.", LE);
  assert.equal(pickering.kind, "closure");
  assert.deepEqual(pickering.segments[0].stationCodes, ["PIN", "RO", "GU", "EG", "SC", "DA", "UN"]);

  assert.deepEqual(interpretNotice("There will be no GO train service on Lakeshore East. GO buses will replace train service.", LE), {
    kind: "closure", segments: [], direction: "both", summary: "There will be no GO train service on Lakeshore East. GO buses will replace train service.",
  });
  assert.equal(interpretNotice("There will be no GO train service.\nGO buses will run between Allandale Waterfront and Rutherford GO.", BR).kind, "closure");

  const partial = interpretNotice("GO trains will run between Old Elm/Mount Joy GO to Unionville GO.", ST);
  assert.equal(partial.kind, "partial");
  assert.deepEqual(partial.segments[0].stationCodes, ["LI", "ST", "MJ", "MR", "CE", "UI"]);

  const westHarbour = interpretNotice("There will be no GO train service between West Harbour GO and Union Station.", LW);
  assert.deepEqual([westHarbour.segments[0].from.name, westHarbour.segments[0].to.name], ["West Harbour", "Union Station"]);
  assert.equal(westHarbour.segments[0].stationCodes[0], "WR");
  assert.equal(westHarbour.segments[0].stationCodes.at(-1), "UN");

  assert.equal(interpretNotice("Trains will run on an hourly schedule between West Harbour GO and Union Station.", LW).kind, "reduced");
  assert.equal(interpretNotice("The last trains departing Union Station will not run.\nMore details to follow.", LW).kind, "evening");
  assert.equal(interpretNotice("Something entirely new is happening.", LW).kind, "adjustment");
});

test("station matching stays on the line and refuses to guess", () => {
  assert.equal(matchStation("Guelph Central GO", line("KI")), "GL");
  assert.equal(matchStation("Union Station", line("KI")), "UN");
  assert.equal(matchStation("Oshawa", line("LE")), "OS");
  assert.equal(matchStation("Hamilton GO Centre", line("LW")), "HA");
  assert.equal(matchStation("St. Catharines GO", line("LW")), "SCTH");
  assert.equal(matchStation("Guelph Central GO", line("LE")), null);
  assert.equal(matchStation("Hwy 407 Bus Terminal", line("BR")), null);
});

test("fails soft: unknown stations keep the notice, odd drawers are skipped", () => {
  const html = page([
    { heading: "Saturday and Sunday, Dec. 12 and 13", paragraphs: ["No GO train service between Atlantis GO and Union Station."] },
    { heading: "Coming this spring", paragraphs: ["Details to come."] },
    { heading: "Saturday, Jan. 30", paragraphs: ["We're doing something new."] },
  ]);
  const { closures, skipped } = parseNoticePage(html, line("KI"), savedAt);
  assert.equal(skipped, 1);
  assert.equal(closures.length, 2);
  assert.equal(closures[0].kind, "closure");
  assert.deepEqual(closures[0].segments[0].from, { code: null, name: "Atlantis" });
  assert.deepEqual(closures[0].segments[0].stationCodes, []);
  assert.equal(closures[1].kind, "adjustment");
});

test("fails soft: a changed page throws so the collector keeps the last good records", () => {
  assert.throws(() => extractDrawers("<html><body>Redesigned</body></html>"), /data missing/);
  assert.throws(() => extractDrawers('<script id="__NEXT_DATA__" type="application/json">{oops</script>'), /unreadable/);
  assert.throws(() => parseNoticePage(page([{ heading: "Weekend one", paragraphs: ["x"] }, { heading: "Weekend two", paragraphs: ["y"] }]), line("KI"), savedAt), /dates unreadable/);
  // A page with no drawers is simply "nothing planned" (Milton, Richmond Hill today).
  assert.deepEqual(parseNoticePage(page([]), line("MI"), savedAt).closures, []);

  const previous: PlannedClosuresSnapshot = mergeSnapshot(null, [{ line: line("KI"), parsed: parseNoticePage(kitchenerHTML, line("KI"), savedAt) }], savedAt);
  const merged = mergeSnapshot(previous, [
    { line: line("KI"), error: "Notice page data missing" },
    { line: line("MI"), parsed: { closures: [], drawers: 0, skipped: 0 } },
  ], new Date("2026-12-14T17:00:00Z"));
  assert.equal(merged.lines.KI.ok, false);
  assert.equal(merged.lines.MI.ok, true);
  // Kept from the last good fetch, minus the Dec 12–13 weekend that has now passed.
  assert.equal(merged.closures[0].startDate, "2027-02-06");
  assert.equal(merged.closures.length, 5);
});
