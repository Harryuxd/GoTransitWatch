# Android waitlist endpoint

The static form sends same-origin JSON to `POST /api/android-waitlist`:

```json
{"email":"rider@example.com","consent":true,"website":""}
```

`website` is a hidden honeypot field. Success is `{ "ok": true, "message": "…" }`; failures have `ok: false` and a user-safe message. The function confirms Discord delivery before reporting success. Keep the form disabled while its request is pending.

## Cloudflare Pages setup

Deploy from the repository root with `site/web` as the static output directory. Keep `functions/api/android-waitlist.js` at the repository root so Pages includes the endpoint. Static-only hosts and opening HTML from disk cannot run this function.

Configure these bindings in the Pages project for production and any preview environment used to collect signups:

- Secret `ANDROID_WAITLIST_DISCORD_WEBHOOK`: the Discord webhook URL. Set it through the Cloudflare secret controls; never add it to source, frontend JavaScript, build variables exposed to browsers, or logs.
- KV namespace binding `WAITLIST_GUARD`: a namespace dedicated to signup protection. Both bindings are required; incomplete configuration returns HTTP 503.

The webhook must be an HTTPS `discord.com/api/webhooks/<id>/<token>` URL. The function appends `wait=true` and disables mentions. Discord receives the normalized email, the Android launch update purpose, consent confirmation, and a UTC timestamp. It receives no client IP or user-agent from this function. Restrict the Discord channel to the people managing the waitlist; remove collected emails when no longer needed. The webhook is a notification destination, not a mailing-list service.

## Protection and failure behavior

Request bodies are streamed with a 2048-byte limit. Only same-origin requests with JSON, a bounded valid email, and explicit consent are accepted. Preview URLs work because the allowed Origin is the current request URL's origin. There is no cross-origin access header.

KV stores only HMAC-SHA256 fingerprints and attempt timestamps. Email fingerprints expire after 30 days; IP fingerprints incorporate the UTC date and attempt records expire after ten minutes. The server-only webhook secret keys the fingerprints, preventing simple offline email/IP dictionary matching. Changing the webhook secret resets the effective fingerprints.

Each IP gets five attempts per rolling ten minutes, with a fresh key at UTC midnight. A missing Cloudflare client IP uses a shared anonymous bucket. This is **best effort**: KV is eventually consistent, and concurrent reads/writes are not atomic. Parallel requests or requests arriving through different Cloudflare locations can bypass the count or cause duplicate notifications. Use a Durable Object or Cloudflare rate limiting if strict enforcement is needed.

An email confirmed delivered in the previous 30 days gets a successful response without another Discord post. KV failures before delivery return 503. If the final deduplication write fails after Discord accepted the email, the function still returns success because the signup reached Discord; a later submission can produce a duplicate. Network failures/timeouts can also leave delivery uncertain, so retries can duplicate a message. The ten-second Discord timeout and upstream failures return safe error messages; HTTP 429 includes bounded `Retry-After` advice.

## Verification

```sh
node --test tests/android-waitlist.test.mjs
```

This command uses Node 25, which detects the handler's ES module syntax automatically. On Node 22, use `node --experimental-default-type=module --test tests/android-waitlist.test.mjs`; Node 25 has removed that flag. Tests mock both Discord and KV and never send real emails or webhook messages. Pages Functions and KV contracts follow the [Pages handler reference](https://developers.cloudflare.com/pages/functions/api-reference/) and [KV put reference](https://developers.cloudflare.com/kv/api/write-key-value-pairs/).
