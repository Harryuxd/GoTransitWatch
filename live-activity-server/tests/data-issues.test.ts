import assert from "node:assert/strict";
import { test } from "node:test";
import { discordPayload, validateDataIssueReport } from "../lib/data-issues.js";

const report = {
  reportID: "abc",
  title: "Trip 1977 · Union Station → Niagara Falls",
  categories: [
    { section: "Delay or cancellation", label: "Not showing a delay" },
    { section: "Platform", label: "Platform is wrong or missing" },
  ],
  details: "Board said platform 9, app says 12. @everyone",
  summary: [{ name: "Line", value: "Lakeshore West" }],
  trip: { tripNumber: "1977" },
  diagnostics: "[12:00] [API] ok",
  app: { version: "1.0", build: "42", os: "iOS 27.0", device: "iPhone" },
};

test("a report needs at least one selected issue", () => {
  assert.throws(() => validateDataIssueReport({ ...report, categories: [] }), /at least one issue/);
});

test("Discord payload groups issues by section, keeps notes, and never pings", () => {
  const payload = discordPayload(validateDataIssueReport(report));
  const embed = payload.embeds[0];
  assert.match(embed.description, /\*\*Platform\*\*\n• Platform is wrong or missing/);
  assert.match(embed.description, /Board said platform 9/);
  assert.deepEqual(payload.allowed_mentions, { parse: [] });
  assert.deepEqual(payload.attachments.map((a) => a.filename), ["trip.json", "diagnostics.txt"]);
  assert.equal(embed.fields[0].value, "Lakeshore West");
});

test("oversized diagnostics are rejected", () => {
  assert.throws(() => validateDataIssueReport({ ...report, diagnostics: "x".repeat(600 * 1024) }), /too large/);
});
