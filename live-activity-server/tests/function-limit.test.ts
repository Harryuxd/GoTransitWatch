import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const HOBBY_FUNCTION_LIMIT = 12;
/** Files under api/ that Vercel deploys (it skips names starting with _ or . and .d.ts). */
function functionFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    if (/^[._]/.test(entry.name)) return [];
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return functionFiles(path);
    return /\.(ts|js|mjs|cjs)$/.test(entry.name) && !entry.name.endsWith(".d.ts") ? [path] : [];
  });
}
function assertWithinLimit(files: string[]): void {
  assert.ok(files.length <= HOBBY_FUNCTION_LIMIT,
    `Vercel Hobby allows ${HOBBY_FUNCTION_LIMIT} functions; api/ has ${files.length}`);
}

test("api/ stays within the Vercel Hobby function limit", () => {
  assertWithinLimit(functionFiles(new URL("../api", import.meta.url).pathname.replaceAll("%20", " ")));
});

test("a thirteenth function fails the limit", () => {
  const dir = mkdtempSync(join(tmpdir(), "functions-"));
  try {
    mkdirSync(join(dir, "nested"));
    for (let i = 0; i < 13; i++) writeFileSync(join(dir, i % 2 ? "nested" : "", `f${i}.ts`), "");
    assert.equal(functionFiles(dir).length, 13);
    assert.throws(() => assertWithinLimit(functionFiles(dir)), /allows 12 functions/);
  } finally { rmSync(dir, { recursive: true }); }
});
