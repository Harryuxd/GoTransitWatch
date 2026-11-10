import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { importSPKI, jwtVerify } from "jose";
import { allowedMapOrigin, createMapsToken } from "../lib/maps-token.js";
import handler from "../api/maps-token/index.js";

test("Maps tokens bind to the requesting website, scope and short lifetime", async () => {
  const pair = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const saved = { ...process.env };
  try {
    process.env.MAPKIT_PRIVATE_KEY = pair.privateKey.export({ type: "pkcs8", format: "pem" }).toString();
    process.env.MAPKIT_KEY_ID = "TESTKEY123";
    process.env.MAPKIT_TEAM_ID = "TESTTEAM12";
    const now = Math.floor(Date.now() / 1000);
    const { token, expiresAt } = await createMapsToken("https://gotransitwatch.ca", now);
    const publicKey = await importSPKI(pair.publicKey.export({ type: "spki", format: "pem" }).toString(), "ES256");
    const verified = await jwtVerify(token, publicKey, { issuer: "TESTTEAM12" });
    assert.equal(verified.payload.origin, "https://gotransitwatch.ca");
    assert.equal(verified.payload.scope, "mapkit_js");
    assert.equal(verified.protectedHeader.kid, "TESTKEY123");
    assert.equal(expiresAt - now, 600);
    assert.equal(verified.payload.exp, expiresAt);
    assert.doesNotMatch(JSON.stringify(verified.payload), /PRIVATE KEY/);
  } finally { process.env = saved; }
});

test("Maps authorization rejects missing and lookalike origins and does not expose configuration errors", async () => {
  assert.equal(allowedMapOrigin(undefined), null);
  assert.equal(allowedMapOrigin("https://gotransitwatch.ca.evil.example"), null);
  assert.equal(allowedMapOrigin("https://gotransitwatch.ca/path"), null);
  const response = () => ({ statusCode: 0, body: "", headers: {} as Record<string, string>,
    setHeader(k: string, v: string) { this.headers[k] = v; }, end(v?: string) { this.body = v ?? ""; } });
  const blocked = response();
  await handler({ method: "GET", headers: { origin: "https://evil.example" } } as never, blocked as never);
  assert.equal(blocked.statusCode, 403);
  assert.equal(blocked.headers["Access-Control-Allow-Origin"], undefined);
  const denied = response();
  await handler({ method: "POST", headers: { origin: "https://gotransitwatch.ca" } } as never, denied as never);
  assert.equal(denied.statusCode, 405);
  const saved = process.env.MAPKIT_PRIVATE_KEY;
  try {
    delete process.env.MAPKIT_PRIVATE_KEY;
    const unconfigured = response();
    await handler({ method: "GET", headers: { origin: "https://gotransitwatch.ca" } } as never, unconfigured as never);
    assert.equal(unconfigured.statusCode, 503);
    assert.equal(unconfigured.headers["Cache-Control"], "private, no-store");
    assert.doesNotMatch(unconfigured.body, /MAPKIT|PRIVATE KEY|APNS/);
  } finally { if (saved === undefined) delete process.env.MAPKIT_PRIVATE_KEY; else process.env.MAPKIT_PRIVATE_KEY = saved; }
});

test("Production never authorizes localhost map origins", () => {
  const saved = process.env.VERCEL_ENV;
  try {
    process.env.VERCEL_ENV = "production";
    assert.equal(allowedMapOrigin("http://localhost:8765"), null);
    assert.equal(allowedMapOrigin("https://gotransitwatch.ca"), "https://gotransitwatch.ca");
    process.env.VERCEL_ENV = "preview";
    assert.equal(allowedMapOrigin("http://localhost:8765"), "http://localhost:8765");
  } finally {
    if (saved === undefined) delete process.env.VERCEL_ENV;
    else process.env.VERCEL_ENV = saved;
  }
});
