# Trip sharing (archived Vercel implementation)

Production trip links and the recipient page live on **Framer**: `https://gotrainwatch.ca/trip`.

This folder kept the former Vercel serverless handlers (SSR HTML, `@vercel/og` PNG, `/trip/status`). **Do not deploy** for the app anymore.

See `docs/gotrainwatch-hosting.md` and `framer-components/TripSharePage.tsx`.

## Local dev (optional)

`npm ci && npm test` still validates share payload parsing and the old HTML/PNG generators.
