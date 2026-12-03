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

test("performance view validates station code and preserves existing history routing", async () => {
  assert.equal((await call('/api/stations?view=performance')).statusCode, 400);
  assert.equal((await call('/api/stations?view=performance&code=ZZZZ')).statusCode, 404);
  assert.equal((await call('/api/stations?view=performance&code=BR', 'POST')).statusCode, 405);
  const result = await call('/api/stations?view=performance&code=BR');
  const body = JSON.parse(result.body);
  assert.equal(result.statusCode, 200);
  assert.equal(body.version, 1); assert.equal(body.stationCode, 'BR');
  assert.equal(body.recent.arrivals.averageDelayMinutes, null);
});

test('brief view validates requests and degrades to unavailable without returning a cached all-clear', async t => {
  const keys = ['METROLINX_API_KEY', 'UPSTASH_REDIS_REST_URL', 'UPSTASH_REDIS_REST_TOKEN'];
  const prior = keys.map(key => process.env[key]);
  keys.forEach(key => delete process.env[key]);
  t.after(() => keys.forEach((key, i) => { if (prior[i] === undefined) delete process.env[key]; else process.env[key] = prior[i]; }));
  assert.equal((await call('/api/stations?view=brief')).statusCode, 400);
  assert.equal((await call('/api/stations?view=brief&code=ZZZZ')).statusCode, 404);
  assert.equal((await call('/api/stations?view=brief&code=UN', 'POST')).statusCode, 405);
  const response = await call('/api/stations?view=brief&code=UN&locale=fr-CA');
  const value = JSON.parse(response.body);
  assert.equal(response.statusCode, 200); assert.equal(value.status, 'unavailable'); assert.equal(value.brief, null);
  assert.equal(value.locale, 'fr-CA'); assert.equal(value.sourceUpdatedAt, null);
});
