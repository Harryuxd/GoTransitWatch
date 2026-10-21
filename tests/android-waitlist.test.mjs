import test, { afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { onRequest } from '../functions/api/android-waitlist.js';

const originalFetch = globalThis.fetch;
afterEach(() => { globalThis.fetch = originalFetch; });
const webhook = 'https://discord.com/api/webhooks/123456/fake_test_token';

function kv() {
  const values = new Map();
  const writes = [];
  return {
    values, writes,
    async get(key) { return values.get(key) ?? null; },
    async put(key, value, options) { values.set(key, value); writes.push({ key, value, options }); },
  };
}

function env() { return { ANDROID_WAITLIST_DISCORD_WEBHOOK: webhook, WAITLIST_GUARD: kv() }; }
function request(body = { email: 'rider@example.com', consent: true, website: '' }, options = {}) {
  const { headers, url = 'https://preview.pages.dev/api/android-waitlist', ...rest } = options;
  return new Request(url, {
    method: 'POST',
    headers: { Origin: new URL(url).origin, 'Content-Type': 'application/json', 'CF-Connecting-IP': '192.0.2.5', ...headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
    ...rest,
  });
}
function handle(req = request(), bindings = env()) { return onRequest({ request: req, env: bindings }); }

test('normalizes and delivers confirmed signup without mentions or personal metadata', async () => {
  const bindings = env();
  let call;
  globalThis.fetch = async (url, init) => { call = { url, init }; return new Response('{}'); };
  const response = await handle(request({ email: '  Rider+GO@Example.COM  ', consent: true }), bindings);
  assert.equal(response.status, 200);
  assert.equal(new URL(call.url).searchParams.get('wait'), 'true');
  assert.equal(call.init.redirect, 'manual');
  const payload = JSON.parse(call.init.body);
  assert.deepEqual(payload.allowed_mentions, { parse: [] });
  assert.equal(payload.embeds[0].fields[0].value, 'rider+go@example.com');
  assert.match(payload.embeds[0].timestamp, /^\d{4}-.*Z$/);
  assert.doesNotMatch(call.init.body, /192\.0\.2\.5|user-agent/i);
  assert.equal(response.headers.get('Cache-Control'), 'no-store');
  assert.equal(response.headers.get('X-Content-Type-Options'), 'nosniff');
  assert.doesNotMatch(await response.text(), /fake_test_token|discord\.com/);
  assert.equal(bindings.WAITLIST_GUARD.writes[1].options.expirationTtl, 2592000);
  assert.doesNotMatch(JSON.stringify(bindings.WAITLIST_GUARD.writes), /rider|example|192\.0\.2/);
});

test('rejects unsupported methods, foreign or missing origin, non-JSON, malformed JSON, and large bodies', async () => {
  globalThis.fetch = async () => assert.fail('must not deliver');
  const getResponse = await handle(new Request('https://preview.pages.dev/api/android-waitlist'));
  assert.equal(getResponse.status, 405);
  assert.equal(getResponse.headers.get('Allow'), 'POST');
  assert.equal((await handle(request(undefined, { headers: { Origin: 'https://attacker.test' } }))).status, 403);
  assert.equal((await handle(request(undefined, { headers: { Origin: '' } }))).status, 403);
  assert.equal((await handle(request(undefined, { headers: { 'Content-Type': 'text/plain' } }))).status, 415);
  assert.equal((await handle(request('{'))).status, 400);
  assert.equal((await handle(request('x'.repeat(2049)))).status, 413);
  assert.equal((await handle(request('{}', { headers: { 'Content-Length': '2049' } }))).status, 413);
  const stream = new ReadableStream({ start(controller) { controller.enqueue(new Uint8Array(1024)); controller.enqueue(new Uint8Array(1025)); controller.close(); } });
  assert.equal((await handle(request(undefined, { body: stream, duplex: 'half' }))).status, 413);
});

test('rejects invalid email, consent, and payload shapes', async () => {
  globalThis.fetch = async () => assert.fail('must not deliver');
  for (const body of [null, [], {}, { email: 'rider@example.com' }, { email: 'rider@example.com', consent: 'true' }, { email: 'rider@example.com', consent: true, website: {} }]) {
    assert.equal((await handle(request(body))).status, 400);
  }
  for (const email of ['a@b', 'a\r\n@example.com', '.a@example.com', 'a..b@example.com', 'a@-example.com', `${'a'.repeat(65)}@example.com`, 'a@@example.com']) {
    assert.equal((await handle(request({ email, consent: true }))).status, 400, email);
  }
});

test('fails closed when configuration or guard storage is missing or unavailable', async () => {
  globalThis.fetch = async () => assert.fail('must not deliver');
  for (const bindings of [{}, { ...env(), WAITLIST_GUARD: null }, { ...env(), ANDROID_WAITLIST_DISCORD_WEBHOOK: 'https://evil.test/api/webhooks/1/token' }, { ...env(), ANDROID_WAITLIST_DISCORD_WEBHOOK: '' }]) {
    assert.equal((await handle(request(), bindings)).status, 503);
  }
  const bindings = env();
  bindings.WAITLIST_GUARD.get = async () => { throw new Error('private storage failure'); };
  assert.equal((await handle(request(), bindings)).status, 503);
  bindings.WAITLIST_GUARD.get = async () => null;
  bindings.WAITLIST_GUARD.put = async () => { throw new Error('write failed'); };
  assert.equal((await handle(request(), bindings)).status, 503);
});

test('honeypot returns benign success with no notification or stored personal data', async () => {
  globalThis.fetch = async () => assert.fail('must not deliver');
  const bindings = env();
  assert.equal((await handle(request({ email: 'bot@example.com', consent: true, website: 'spam' }), bindings)).status, 200);
  assert.equal(bindings.WAITLIST_GUARD.writes.length, 0);
});

test('upstream rejection and network failures never mark an email delivered or leak details', async () => {
  for (const failure of [async () => new Response('', { status: 302, headers: { Location: 'https://other.test' } }), async () => new Response('secret upstream details', { status: 500 }), async () => { throw new Error(webhook); }]) {
    globalThis.fetch = failure;
    const bindings = env();
    const response = await handle(request(), bindings);
    assert.equal(response.status, 502);
    assert.doesNotMatch(await response.text(), /secret|fake_test_token|discord\.com/);
    assert.equal(bindings.WAITLIST_GUARD.writes.length, 1);
  }
});

test('Discord 429 preserves bounded retry advice and leaves signup eligible for retry', async () => {
  for (const [upstream, expected] of [['5.1', '6'], ['99999', '3600'], ['garbage', '60'], ['-3', '60']]) {
    globalThis.fetch = async () => new Response('', { status: 429, headers: { 'Retry-After': upstream } });
    const bindings = env();
    const response = await handle(request(), bindings);
    assert.equal(response.status, 429);
    assert.equal(response.headers.get('Retry-After'), expected);
    assert.equal(bindings.WAITLIST_GUARD.writes.length, 1);
  }
});

test('confirmed duplicate email sends only one notification', async () => {
  let calls = 0;
  globalThis.fetch = async () => { calls++; return new Response('{}'); };
  const bindings = env();
  assert.equal((await handle(request(), bindings)).status, 200);
  assert.equal((await handle(request({ email: 'RIDER@EXAMPLE.COM', consent: true }), bindings)).status, 200);
  assert.equal(calls, 1);
});

test('sixth attempt within ten minutes is limited before notification', async () => {
  let calls = 0;
  globalThis.fetch = async () => { calls++; return new Response('{}'); };
  const bindings = env();
  for (let index = 0; index < 5; index++) {
    assert.equal((await handle(request({ email: `rider${index}@example.com`, consent: true }), bindings)).status, 200);
  }
  const response = await handle(request(), bindings);
  assert.equal(response.status, 429);
  assert.ok(Number(response.headers.get('Retry-After')) <= 600);
  assert.equal(calls, 5);
});

test('expired attempt timestamps no longer consume the rate allowance', async () => {
  globalThis.fetch = async () => new Response('{}');
  const bindings = env();
  await handle(request(), bindings);
  const key = bindings.WAITLIST_GUARD.writes[0].key;
  bindings.WAITLIST_GUARD.values.set(key, JSON.stringify(Array(5).fill(Date.now() - 601000)));
  assert.equal((await handle(request({ email: 'other@example.com', consent: true }), bindings)).status, 200);
});

test('bookkeeping failure after confirmed delivery still reports actual success', async () => {
  globalThis.fetch = async () => new Response('{}');
  const bindings = env();
  const put = bindings.WAITLIST_GUARD.put;
  bindings.WAITLIST_GUARD.put = async (key, ...args) => {
    if (key.startsWith('android:delivered:')) throw new Error('outage');
    return put(key, ...args);
  };
  assert.equal((await handle(request(), bindings)).status, 200);
});

test('Discord delivery is aborted after ten seconds and remains retryable', async t => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  let started;
  const ready = new Promise(resolve => { started = resolve; });
  globalThis.fetch = async (_url, { signal }) => new Promise((_resolve, reject) => {
    signal.addEventListener('abort', () => reject(new Error('aborted')), { once: true });
    started();
  });
  const bindings = env();
  const pending = handle(request(), bindings);
  await ready;
  t.mock.timers.tick(10000);
  assert.equal((await pending).status, 502);
  assert.equal(bindings.WAITLIST_GUARD.writes.length, 1);
});
