# App Marketing Context

> Foundation document for all ASO and app-marketing skills (`appeeky/aso-skills`).
> Keep in sync with `docs/app-store/app-store-connect-copy.md` and `memory.md`.
> Last updated: 2026-11-20

## App Overview

- **App Name:** GO transit watch
- **App ID (Apple):** 6761866826
- **App ID (Google Play):** n/a (iOS/iPadOS only; no Android build)
- **Category:** Navigation (primary)
- **Secondary Category:** Travel
- **Platform:** iOS / iPadOS (+ watchOS companion, not in 1.2)
- **Price Model:** Free with a locally managed 30-day Pro preview, then Freemium — GO transit watch Pro at $1.99 CAD/mo, $29.99 CAD/yr, or $59.99 CAD lifetime (sale prices).
- **Launch Date:** Live on the App Store (version 1.1 shipped; 1.2 in TestFlight)
- **Current Version:** 1.2

## Value Proposition

- **Problem:** GO Transit and UP Express riders need their next departure, platform, delays, and live tracking instantly — without digging through menus or a cluttered official app.
- **Target Audience:** Greater Golden Horseshoe / Ontario commuters and occasional riders on GO rail corridors (Lakeshore West/East, Kitchener, Barrie, Richmond Hill, Stouffville, Milton) and UP Express, on iPhone and iPad.
- **Unique Differentiator:** Opens straight to your next departure; live map + GPS; Live Activities / Dynamic Island / CarPlay countdown and platform; historical Performance & Stats (free); clean native design.
- **Elevator Pitch:** GO transit watch shows your next GO train or bus the moment you open it — live departures, platforms, delays, and tracking in a fast, native app.

## Competitors

| App | App ID | Strengths | Weaknesses |
|-----|--------|-----------|------------|
| GO Transit (official, Metrolinx) | n/a | Official data, tickets/PRESTO | Slower, cluttered, no Live Activities |
| Transit (transitapp.com) | 498151501 | Multi-agency, polished | Generalist, not GO-specialized, subscription |
| Google Maps / Apple Maps | n/a | Universal routing | No GO-specific platforms, tracking, or reliability history |

## Current ASO State

- **Title:** GO transit watch
- **Subtitle:** GO schedules, departures, map
- **Keyword Field:** go transit,gotrain,commuter rail,transit departures,train schedule,trip planner,union station,widgets
- **Rating:** (track in App Store Connect / Appeeky)
- **Primary Keywords:** go transit, go train, union station, commuter rail, train schedule

## Goals

1. Discovery — expand organic search to Ontario's most-spoken languages beyond English/French.
2. Conversion — grow installs among multilingual GTA/Ontario riders via localized listings.
3. Retention — convert 30-day Pro preview users to paid after preview ends.

## Resources

- **Budget:** Indie / solo; AI-assisted translation (Xcode agentic localization + Cursor), human review pass before release.
- **Team:** Solo developer (Harry).
- **Tools:** Xcode String Catalogs, App Store Connect, PostHog analytics, AdMob (free tier), appeeky/aso-skills.
- **Constraints:** No account system; tickets deep-link out to GO (no ticket sales); must remain independent of Metrolinx branding.

## Markets

- **Primary:** Canada (Ontario / Greater Golden Horseshoe). App Store default locale `en-CA`.
- **Secondary:** Canadian App Store additional locales targeting Ontario's most-spoken languages.
- **Languages (Phase 1 localization — Ontario top 6):**
  - English (Canada) — `en-CA` (source)
  - French (Canada) — `fr-CA`
  - Chinese, Simplified — `zh-Hans`
  - Chinese, Traditional — `zh-Hant`
  - Punjabi — `pa`
  - Spanish (Mexico) — `es-MX`
  - Hindi — `hi`
