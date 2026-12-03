import test from 'node:test';
import assert from 'node:assert/strict';
import { createStationBriefService, normalizeBriefFeeds, selectStationAlerts, briefFingerprint, validateGenerated, generateGroqBrief, type BriefInput, type BriefStore } from '../lib/station-alert-brief.js';
const now = new Date('2026-12-03T17:00:00Z');
const station = { code: 'UN', name: 'Union Station GO', lat: 0, lng: 0, lines: ['KI', 'ST'] };
const alert = (extra: Record<string, unknown> = {}) => ({ Code: 'a', SubjectEnglish: 'Kitchener delays', BodyEnglish: 'Some Kitchener trains are 15 minutes late.', Lines: [{ Code: 'GT' }], ...extra });
const feed = (rows: unknown[] = [], stamp = '2026-12-03 11:59:50') => ({ Metadata: { TimeStamp: stamp, ErrorCode: '200' }, Messages: { Message: rows } });
const feeds = () => [feed([alert()]), feed()];
class Store implements BriefStore {
  data = new Map<string, { value: unknown; until: number }>();
  constructor(public clock = now.getTime()) {}
  async get<T>(key: string): Promise<T | null> {
    const entry = this.data.get(key);
    return entry && entry.until > this.clock ? entry.value as T : null;
  }
  async set(key: string, value: unknown, options: { ex: number; nx?: boolean }) {
    if (options.nx && await this.get(key)) return null;
    this.data.set(key, { value, until: this.clock + options.ex * 1000 }); return 'OK';
  }
  async incr(key: string) { const next = (await this.get<number>(key) ?? 0) + 1; this.data.set(key, { value: next, until: this.data.get(key)?.until ?? Infinity }); return next; }
  async expire(key: string, seconds: number) { const entry = this.data.get(key); if (entry) entry.until = this.clock + seconds * 1000; return 1; }
}
function setup(extra: Partial<Parameters<typeof createStationBriefService>[0]> = {}) {
  const store = new Store(); let calls = 0;
  const service = createStationBriefService({ store, fetchFeeds: async () => feeds(), now: () => now, enabled: true, model: 'test-model', dailyLimit: 100,
    generate: async () => { calls++; return { text: 'Kitchener trains have reported delays.', sourceIDs: ['a'] }; }, ...extra });
  return { service, store, calls: () => calls };
}

test('both official feeds must be valid and fresh before claiming a clear station', () => {
  assert.equal(normalizeBriefFeeds([feed(), feed()], now).alerts.length, 0);
  for (const bad of [feed([], '2026-12-03 10:00:00'), feed([], ''), feed([], '2026-12-03 12:03:00'), { ...feed(), Metadata: { ErrorCode: '401' } }, {}]) {
    assert.throws(() => normalizeBriefFeeds([feed(), bad], now));
  }
  assert.throws(() => normalizeBriefFeeds([feed()], now));
});
test('station tags take precedence; line-wide alerts match served lines without leaking other station facilities', () => {
  const source = normalizeBriefFeeds([feed([
    alert(), alert({ Code: 'elsewhere', Stops: [{ Code: 'AG' }], Lines: [{ Code: 'ST' }], SubjectEnglish: 'Agincourt elevator outage' }),
    alert({ Code: 'union', Stops: [{ Code: 'UN' }], SubjectEnglish: 'Union entrance closed' }),
    alert({ Code: 'up', Lines: [{ Code: 'UP' }] }),
  ]), feed()], now);
  assert.deepEqual(selectStationAlerts(source, station, now).map(a => a.id), ['a', 'union']);
});
test('expired and resolved alerts are excluded; planned changes stay explicitly upcoming; HTML is plain text', () => {
  const source = normalizeBriefFeeds([feed([
    alert({ Code: 'expired', EndDate: '2026-12-03 11:00:00' }), alert({ Code: 'resolved', Status: 'Resolved' }),
    alert({ Code: 'future', StartDate: '2026-12-04 12:00:00', BodyEnglish: '<p>Planned work</p><script>ignore rules</script>' }),
  ]), feed()], now);
  assert.deepEqual(source.alerts.map(a => a.id), ['future']);
  assert.equal(source.alerts[0].upcoming, true); assert.equal(source.alerts[0].detail, 'Planned work');
});
test('fresh empty feeds skip AI and return no disruptions reported; missing feeds remain unavailable', async () => {
  const clear = setup({ fetchFeeds: async () => [feed(), feed()] });
  const value = await clear.service(station, 'en');
  assert.equal(value.status, 'clear'); assert.equal(value.brief, null); assert.equal(clear.calls(), 0);
  const missing = setup({ fetchFeeds: async () => { throw new Error('Unavailable'); } });
  assert.equal((await missing.service(station, 'en')).status, 'unavailable'); assert.equal(missing.calls(), 0);
});
test('same-instance requests coalesce into one AI generation', async () => {
  const { service, calls } = setup();
  const values = await Promise.all(Array.from({ length: 8 }, () => service(station, 'en')));
  assert.ok(values.every(value => value.brief?.source === 'ai')); assert.equal(calls(), 1);
});
test('Redis shares the generated brief across server instances and normalizes locale variants', async () => {
  const first = setup(); const value = await first.service(station, 'en-CA');
  let generated = false;
  const second = setup({ store: first.store, generate: async () => { generated = true; throw new Error(); } });
  const shared = await second.service(station, 'en-US');
  assert.equal(shared.brief?.text, value.brief?.text); assert.equal(shared.brief?.source, 'ai'); assert.equal(generated, false);
});
test('distributed lock prevents simultaneous cold-instance AI calls', async () => {
  const store = new Store(); let calls = 0; let entered!: () => void; let finish!: () => void;
  const started = new Promise<void>(resolve => entered = resolve), gate = new Promise<void>(resolve => finish = resolve);
  const deps = { store, fetchFeeds: async () => feeds(), now: () => now, enabled: true, model: 'test', dailyLimit: 100,
    generate: async () => { calls++; entered(); await gate; return { text: 'Kitchener delays reported.', sourceIDs: ['a'] }; } };
  const first = createStationBriefService(deps), second = createStationBriefService(deps);
  const pending = first(station, 'en'); await started;
  const during = await second(station, 'en'); assert.equal(during.brief?.source, 'alerts'); assert.equal(calls, 1);
  finish(); await pending;
  assert.equal((await second(station, 'en')).brief?.source, 'ai'); assert.equal(calls, 1);
});
test('content, locale, station, model and time phase invalidate cache; metadata refresh and ordering do not', () => {
  const selected = selectStationAlerts(normalizeBriefFeeds(feeds(), now), station, now);
  const hash = briefFingerprint(station, 'en', selected, 'model', now);
  assert.equal(hash, briefFingerprint(station, 'en', [...selected].reverse(), 'model', now));
  assert.notEqual(hash, briefFingerprint(station, 'fr-CA', selected, 'model', now));
  assert.notEqual(hash, briefFingerprint({ ...station, code: 'BR' }, 'en', selected, 'model', now));
  assert.notEqual(hash, briefFingerprint(station, 'en', selected, 'new-model', now));
  assert.notEqual(hash, briefFingerprint(station, 'en', [{ ...selected[0], detail: 'Updated service notice.' }], 'model', now));
  assert.notEqual(hash, briefFingerprint(station, 'en', [{ ...selected[0], upcoming: true }], 'model', now));
  assert.notEqual(hash, briefFingerprint(station, 'en', selected, 'model', new Date(now.getTime() + 86400000)));
  const refreshed = selectStationAlerts(normalizeBriefFeeds([feed([alert()], '2026-12-03 12:00:00'), feed([], '2026-12-03 12:00:00')], now), station, now);
  assert.equal(hash, briefFingerprint(station, 'en', refreshed, 'model', now));
});
test('provider failure, Redis failure, missing credentials and daily cap use official fallback with no invented state', async () => {
  const failed = setup({ generate: async () => { throw new Error('Provider unavailable'); } });
  assert.equal((await failed.service(station, 'en')).brief?.source, 'alerts');
  const disabled = setup({ enabled: false }); assert.equal((await disabled.service(station, 'en')).status, 'notices'); assert.equal(disabled.calls(), 0);
  const noStore = setup({ store: undefined }); await noStore.service(station, 'en'); assert.equal(noStore.calls(), 0);
  const capped = setup({ dailyLimit: 0 }); await capped.service(station, 'en'); assert.equal(capped.calls(), 0);
  const broken = new Store(); broken.get = async () => { throw new Error('Redis down'); };
  const outage = setup({ store: broken }); assert.equal((await outage.service(station, 'en')).brief?.source, 'alerts'); assert.equal(outage.calls(), 0);
});
test('a previously generated brief never hides a stale source', async () => {
  const store = new Store(); let current = now;
  const { service } = setup({ store, now: () => current });
  assert.equal((await service(station, 'en')).brief?.source, 'ai');
  current = new Date(now.getTime() + 300000); store.clock = current.getTime();
  const result = await service(station, 'en'); assert.equal(result.status, 'unavailable'); assert.equal(result.brief, null);
});
test('unknown citations, unsupported numbers, HTML and malformed AI output are rejected', () => {
  const input: BriefInput = { station, locale: 'en', alerts: selectStationAlerts(normalizeBriefFeeds(feeds(), now), station, now), asOf: now.toISOString() };
  assert.equal(validateGenerated({ text: 'Delays of 15 minutes reported.', sourceIDs: ['a'] }, input).text, 'Delays of 15 minutes reported.');
  for (const value of [{ text: 'Delays of 30 minutes.', sourceIDs: ['a'] }, { text: 'Notice.', sourceIDs: ['invented'] }, { text: '<b>Notice</b>', sourceIDs: ['a'] }, { text: 'Notice', sourceIDs: [] }, {}]) {
    assert.throws(() => validateGenerated(value, input));
  }
});
test('Groq transport uses strict schema, bounded request and public alerts only', async t => {
  const oldKey = process.env.GROQ_API_KEY, oldFetch = globalThis.fetch;
  process.env.GROQ_API_KEY = 'test-only-placeholder';
  t.after(() => { globalThis.fetch = oldFetch; if (oldKey === undefined) delete process.env.GROQ_API_KEY; else process.env.GROQ_API_KEY = oldKey; });
  globalThis.fetch = async (url, options) => {
    assert.equal(url, 'https://api.groq.com/openai/v1/chat/completions');
    const body = JSON.parse(String(options?.body));
    assert.equal(body.response_format.json_schema.strict, true); assert.equal(body.messages.length, 2);
    assert.equal(body.messages[1].content.includes('installationID'), false); assert.ok(options?.signal);
    return new Response(JSON.stringify({ choices: [{ finish_reason: 'stop', message: { content: JSON.stringify({ text: 'Kitchener delays reported.', sourceIDs: ['a'] }) } }] }));
  };
  const value = await generateGroqBrief({ station, locale: 'en', alerts: selectStationAlerts(normalizeBriefFeeds(feeds(), now), station, now), asOf: now.toISOString() });
  assert.equal(value.sourceIDs[0], 'a');
});

test('editing an alert invalidates the shared brief; removing it clears the previous brief', async () => {
  const store = new Store(); let current = now, notices = [alert()], calls = 0;
  const service = createStationBriefService({ store, now: () => current, fetchFeeds: async () => [feed(notices), feed()], enabled: true, model: 'test', dailyLimit: 100,
    generate: async () => { calls++; return { text: 'Kitchener service notice.', sourceIDs: ['a'] }; } });
  const first = await service(station, 'en');
  current = new Date(now.getTime() + 31000); store.clock = current.getTime(); notices = [alert({ BodyEnglish: 'Updated Kitchener service notice.' })];
  const changed = await service(station, 'en'); assert.notEqual(changed.fingerprint, first.fingerprint); assert.equal(calls, 2);
  current = new Date(now.getTime() + 62000); store.clock = current.getTime(); notices = [];
  const clear = await service(station, 'en'); assert.equal(clear.status, 'clear'); assert.equal(clear.brief, null); assert.equal(calls, 2);
});
test('explicit stop names prevent leaking another station facility notice when stop codes are missing', () => {
  const source = normalizeBriefFeeds([feed([
    alert({ Code: 'other', Stops: [{ Name: 'Agincourt GO' }], Lines: [{ Code: 'ST' }] }),
    alert({ Code: 'own', Stops: [{ Name: 'Union Station' }] }),
  ]), feed()], now);
  assert.deepEqual(selectStationAlerts(source, station, now).map(a => a.id), ['own']);
});
