import test from "node:test";
import assert from "node:assert/strict";
import handler from "../api/stations/index.js";

async function call(url: string, method = "GET") {
  const headers: Record<string, string> = {};
  const out = { statusCode: 0, body: "", headers, setHeader(k: string, v: string) { headers[k.toLowerCase()] = v; }, end(b = "") { out.body = b; } };
  await handler({ url, method } as never, out as never);
  return out;
}

test("history requests reach the history handler on either side of the rewrite", async () => {
  for (const url of ["/api/stations/history?code=ZZZZ", "/api/stations?view=history&code=ZZZZ"]) {
    const res = await call(url);
    assert.equal(res.statusCode, 404);
    assert.match(res.headers["cache-control"], /s-maxage=300/);
  }
});

test("plain station requests keep the dashboard handler", async () => {
  const res = await call("/api/stations?code=ZZZZ");
  assert.equal(res.statusCode, 404);
  assert.match(res.headers["cache-control"], /s-maxage=30,/);
});

test("an unavailable history response carries a coarse status and no error text", async () => {
  const body = JSON.parse((await call("/api/stations/history")).body);
  assert.deepEqual(body, { available: false, source: "https://data.gotrain.cc/", lines: [], trips: [], status: "error", lastAttemptAt: null });
});
