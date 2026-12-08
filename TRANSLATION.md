# Translation guidance — GO transit watch

> Read before translating any string in this project (in-app String Catalogs **and** App Store Connect metadata).
> This file is referenced by `AGENTS.md` / `CLAUDE.md` so Xcode Coding Intelligence and Cursor agents follow the same rules.
> Apple's "Localizing your app using agents" workflow applies: Xcode adds languages, builds to extract strings, and sets agent output to `machine_translated`.

## Supported languages (Phase 1 — Ontario's most-spoken languages)

Source language is English (`en`). Translate into every locale below. Apply the set uniformly across every String Catalog (`Localizable.xcstrings`, `InfoPlist.xcstrings`, widget catalog) and all App Store Connect metadata.

| Language | In-app `.xcstrings` (BCP-47) | App Store Connect | Script / notes |
|---|---|---|---|
| English (Canada) | `en` | `en-CA` (+ `en-US`) | Source of truth |
| French (Canada) | `fr-CA` | `fr-CA` | Canadian French transit vocabulary (below) |
| Chinese, Simplified | `zh-Hans` | `zh-Hans` | Mainland Simplified |
| Chinese, Traditional | `zh-Hant` | `zh-Hant` | HK/Canadian Cantonese-friendly where standard |
| Punjabi | `pa` | `pa-IN` | Gurmukhi script; App Store Connect locale verified 2026-12-04 |
| Spanish (Latin America) | `es-MX` | `es-MX` | Latin American Spanish |
| Hindi | `hi` | `hi` | Devanagari script |

## Do NOT translate (proper nouns, brands, official network vocabulary)

Keep these verbatim in every language. They are physical wayfinding, legal, or brand terms — translating them would break the match between the app and real-world signage, GTFS data, and store/legal copy.

- **App & product:** `GO transit watch`, `GO transit watch Pro` (note lowercase "transit" in store/legal copy)
- **Agencies & products:** `GO Transit`, `Metrolinx`, `PRESTO`, `UP Express`, `VIA Rail`, `e-ticket`
- **Connecting carriers:** `TTC`, `MiWay`, `YRT`, `Viva`, `Brampton Transit`, `Züm`, `Durham Region Transit` (`DRT`), `Oakville Transit`
- **GO rail line names + two-letter codes:** `Lakeshore West` (`LW`), `Lakeshore East` (`LE`), `Kitchener` (`KI`), `Barrie` (`BR`), `Richmond Hill` (`RH`), `Stouffville` (`ST`), `Milton` (`MI`), `UP Express` (`UP`)
- **Station & stop names:** Never translate `GOStation` names (`Union Station`, `Bramalea GO`, `Pearson Airport`, `Mount Joy`, etc.) or two-letter station codes (`UN`, `BE`, `PIN`, …), bus route numbers, or trip numbers. Data comes from Metrolinx and must match station signage.
- **URLs / domains:** `gotransitwatch.ca` and any Metrolinx/GO links.

### Composite strings with embedded proper nouns

Translate the **template** and keep the format specifier verbatim — never translate the value substituted in.

- `"Transfer at %@"` → translate "Transfer at", keep `%@` (the station name stays English).
- `"Platform %@"` → translate "Platform", keep `%@`.
- `"Arrival at %@ in %@"` → translate the words, keep positional `%1$@` / `%2$@`.

## SHOULD translate (UI chrome, status, actions, generic transit words)

Status: On Time, Early, Delayed, Cancelled, Boarding, Departed, Scheduled. Chrome: Routes, My Trips, Union, Search, Map, Settings, Departures, Arrivals, Platform, Gate, Transfer at, Direct, Train, Bus, Trains, Buses, Show/Hide stops, Details, Performance & Stats, Alerts. Onboarding CTAs: Get started, Continue, Skip for now. Notifications, reminders, and Live Activity status phrases.

## Canadian French transit glossary (`fr-CA`)

| English | fr-CA |
|---|---|
| Platform | Quai |
| Departures | Départs |
| Arrivals | Arrivées |
| On Time | À l'heure |
| Delayed | Retardé(e) |
| Cancelled | Annulé(e) |
| Boarding | Embarquement |
| Departed | Parti |
| Scheduled | Prévu |
| Transfer at | Correspondance à |
| Train / Bus | Train / Autobus |
| Settings | Réglages |
| My Trips | Mes trajets |
| Search | Rechercher |
| Map | Carte |

## Key term anchors for other languages

| English | zh-Hans | zh-Hant | es-MX | hi | pa (Gurmukhi) |
|---|---|---|---|---|---|
| Platform | 站台 | 月台 | Andén | प्लेटफ़ॉर्म | ਪਲੇਟਫਾਰਮ |
| On Time | 准点 | 準時 | A tiempo | समय पर | ਸਮੇਂ ਸਿਰ |
| Delayed | 延误 | 延誤 | Retrasado | देरी | ਦੇਰੀ |
| Cancelled | 已取消 | 已取消 | Cancelado | रद्द | ਰੱਦ |
| Departures | 出发 | 出發 | Salidas | प्रस्थान | ਰਵਾਨਗੀ |
| Arrivals | 到达 | 到達 | Llegadas | आगमन | ਆਮਦ |

(Anchors only — translate the full catalog idiomatically, not word-for-word.)

## Style & technical rules

- **Terse beats verbose.** Dynamic Island, Lock Screen Live Activities, tab labels, and the yellow platform capsules (`P4 | P5`) have hard horizontal budgets. Prefer the shortest natural phrasing; a label that grows 1.5× will clip or wrap.
- **Format specifiers pass through verbatim.** Never translate `%@`, `%lld`, `%d`. Use positional `%1$@`, `%2$@` when word order changes. Counts must match the source exactly.
- **Plurals:** Use `.xcstrings` plural variations (`one` / `other`, plus `zero`/`few`/`many`/`two` where CLDR requires) for stop counts, minutes, buses, trains, and alert counts. Do not fake plurals with `"(s)"`.
- **State discipline:** Mark every agent-produced translation `"state" : "needs_review"` (Xcode marks `machine_translated`). A human reviewer signs off before shipping.
- **Comments are mandatory.** Every catalog entry needs a `comment:` written for the translator (what the string means / where it appears), not for the engineer.
- **Register:** Follow Apple HIG — informal but respectful. Match the source's tone.

## Baked-in illustration text (not in catalogs)

- `Assets.xcassets/Illustrations/Onboarding/OnboardingSlideNotifications.imageset` has the English phrase **"Never miss your train"** baked into the PNG. The native SwiftUI subtitle/CTA on that page are localizable, but the illustration itself is not. For full localization, export per-locale art or rely on the native headline; documented here so translators know the image text is intentionally untranslated for now.

## Validation

After editing any catalog:

```bash
xcrun xcstringstool print "Go Transit-Tracker/Resources/Localizable.xcstrings"
xcrun xcstringstool print "Go Transit-Tracker/Resources/InfoPlist.xcstrings"
xcrun xcstringstool print "GoTransitTrackerWidgets/Localizable.xcstrings"
```

For App Store Connect metadata, verify byte budgets (the keyword field is **100 bytes**, not characters — CJK/Gurmukhi/Devanagari use ~3 bytes/char) with `wc -c`.

## Automated coverage gate & review workflow

Run `node scripts/check-localization.mjs` (also wired into `scripts/run-ios-tests.sh`). It fails if any translatable key in `Localizable.xcstrings`, `GoTransitTrackerWidgets/Localizable.xcstrings` or `InfoPlist.xcstrings` is missing a supported locale, has mismatched format specifiers, or drops a protected term (`GO Transit`, `Metrolinx`, `PRESTO`, `UP Express`, `VIA Rail`, `GO transit watch`).

- Export per-language review sheets: `node scripts/check-localization.mjs --export-review` → `docs/localization/review/<locale>.md`.
- A reviewer marks `[x]` on approved rows (and may edit the translation column); import with `node scripts/check-localization.mjs --import-review` to move approved entries from `needs_review` to `translated`.
- Server-pushed notification templates live in `live-activity-server/lib/i18n/messages.json` and are checked by `live-activity-server/tests/i18n.test.ts`.
