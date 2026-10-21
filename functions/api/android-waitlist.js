const MAX_BODY_BYTES = 2048;
const WINDOW_MS = 10 * 60 * 1000;
const DEDUP_SECONDS = 30 * 24 * 60 * 60;

function reply(status, message, headers = {}) {
  return new Response(JSON.stringify({ ok: status < 400, message }), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      ...headers,
    },
  });
}

async function readBody(request) {
  if (Number(request.headers.get('Content-Length')) > MAX_BODY_BYTES) {
    throw new RangeError('body');
  }
  if (!request.body) throw new SyntaxError('body');
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY_BYTES) {
        await reader.cancel();
        throw new RangeError('body');
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
}

function normalizeEmail(value) {
  if (typeof value !== 'string' || /[\r\n\x00-\x1f\x7f]/.test(value)) return null;
  const email = value.trim().toLowerCase();
  if (email.length > 254) return null;
  const parts = email.split('@');
  if (parts.length !== 2) return null;
  const [local, domain] = parts;
  if (!local || local.length > 64 || local.startsWith('.') || local.endsWith('.') || local.includes('..')) return null;
  if (!/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+$/.test(local)) return null;
  const labels = domain.split('.');
  if (labels.length < 2 || !labels.every(label => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(label))) return null;
  return email;
}

async function fingerprint(secret, value) {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const digest = await crypto.subtle.sign('HMAC', key, encoder.encode(value));
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
}

function webhookUrl(secret) {
  try {
    const url = new URL(secret);
    if (url.protocol !== 'https:' || url.hostname !== 'discord.com' || url.port || url.username || url.password || !/^\/api\/webhooks\/\d+\/[A-Za-z0-9_-]+$/.test(url.pathname)) return null;
    url.search = '';
    url.hash = '';
    url.searchParams.set('wait', 'true');
    return url;
  } catch {
    return null;
  }
}

export async function onRequest({ request, env }) {
  if (request.method !== 'POST') return reply(405, 'Use POST to join the waitlist.', { Allow: 'POST' });
  if (request.headers.get('Origin') !== new URL(request.url).origin) return reply(403, 'Please submit the form from this website.');
  if (request.headers.get('Content-Type')?.split(';')[0].trim().toLowerCase() !== 'application/json') return reply(415, 'Please submit JSON.');

  let body;
  try {
    body = await readBody(request);
  } catch (error) {
    return error instanceof RangeError ? reply(413, 'This request is too large.') : reply(400, 'Please check the form and try again.');
  }
  if (!body || typeof body !== 'object' || Array.isArray(body)) return reply(400, 'Please check the form and try again.');
  const email = normalizeEmail(body.email);
  if (!email) return reply(400, 'Enter a valid email address.');
  if (body.consent !== true) return reply(400, 'Please agree to receive Android launch updates.');
  if (body.website !== undefined && typeof body.website !== 'string') return reply(400, 'Please check the form and try again.');

  const secret = env?.ANDROID_WAITLIST_DISCORD_WEBHOOK;
  const url = typeof secret === 'string' ? webhookUrl(secret) : null;
  const guard = env?.WAITLIST_GUARD;
  if (!url || typeof guard?.get !== 'function' || typeof guard?.put !== 'function') return reply(503, 'The waitlist is temporarily unavailable. Please try again later.');
  const success = () => reply(200, "You're on the list. We'll email you when Android is ready.");
  if (body.website?.trim()) return success();

  const now = Date.now();
  let emailKey;
  try {
    const day = new Date(now).toISOString().slice(0, 10);
    const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
    const ipKey = `android:attempts:${await fingerprint(secret, `ip:${day}:${ip}`)}`;
    emailKey = `android:delivered:${await fingerprint(secret, `email:${email}`)}`;
    const rawAttempts = await guard.get(ipKey);
    const attempts = rawAttempts === null ? [] : JSON.parse(rawAttempts);
    if (!Array.isArray(attempts) || attempts.some(time => !Number.isFinite(time))) throw new Error('guard');
    const recent = attempts.filter(time => time > now - WINDOW_MS);
    if (recent.length >= 5) return reply(429, 'Too many attempts. Please try again in a few minutes.', { 'Retry-After': String(Math.max(1, Math.ceil((recent[0] + WINDOW_MS - now) / 1000))) });
    await guard.put(ipKey, JSON.stringify([...recent, now]), { expirationTtl: 600 });
    if (await guard.get(emailKey)) return success();
  } catch {
    return reply(503, 'The waitlist is temporarily unavailable. Please try again later.');
  }

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 10_000);
  try {
    const response = await fetch(url.toString(), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      signal: controller.signal,
      redirect: 'manual',
      body: JSON.stringify({
        allowed_mentions: { parse: [] },
        embeds: [{
          title: 'GO Transit Tracker · Android waitlist',
          fields: [
            { name: 'Email', value: email },
            { name: 'Purpose', value: 'Android launch updates' },
            { name: 'Consent', value: 'Yes — requested Android launch updates' },
          ],
          timestamp: new Date(now).toISOString(),
        }],
      }),
    });
    if (response.status === 429) {
      const seconds = Number(response.headers.get('Retry-After'));
      const retry = Number.isFinite(seconds) && seconds > 0 ? Math.min(3600, Math.max(1, Math.ceil(seconds))) : 60;
      return reply(429, 'The waitlist is busy. Please try again shortly.', { 'Retry-After': String(retry) });
    }
    if (!response.ok) return reply(502, 'We could not save your email. Please try again shortly.');
  } catch {
    return reply(502, 'We could not confirm your signup. Please try again shortly.');
  } finally {
    clearTimeout(timeout);
  }

  // Delivery already succeeded. A bookkeeping outage must not turn it into a
  // reported failure and prompt the person to submit their email again.
  try {
    await guard.put(emailKey, '1', { expirationTtl: DEDUP_SECONDS });
  } catch {
    // KV is best effort: an outage here can allow a later duplicate notification.
  }
  return success();
}
