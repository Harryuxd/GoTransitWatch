# Agent guidance — GO transit watch

## Project memory

Read `memory.md` at the repo root first. It is the source of truth for features, tabs, Pro gates, and recent product decisions. Keep it current when features or architecture change.

## Agent history

Past Claude Code / Codex / Cursor conversations are archived in `docs/agent-history/` (start at `INDEX.md`). Consult it when you need the rationale behind a past decision. At the end of a substantial session, run `node scripts/export-agent-history.mjs` and include the result in the commit. Never put secrets in transcripts you intend to keep.

## Localization & translation

When adding languages, updating String Catalogs (`*.xcstrings`), translating strings, adding plural variants, or preparing App Store Connect metadata, follow **`TRANSLATION.md`** at the repo root. It defines:

- The supported Ontario languages (`en`, `fr-CA`, `zh-Hans`, `zh-Hant`, `pa`, `es-MX`, `hi`) and their App Store Connect locale codes.
- The do-not-translate glossary (station names, GO line names + codes, `GO Transit`, `Metrolinx`, `PRESTO`, `UP Express`, `PRESTO`, connecting carriers, URLs).
- Composite-string rules (translate the template, keep `%@` / positional specifiers verbatim).
- Compact-UI constraints for Dynamic Island / Live Activities / tab labels / platform capsules.
- Plural handling, `needs_review` / `machine_translated` state discipline, mandatory translator comments, and `xcstringstool` validation.

Do not translate proper nouns, brand names, station names, or line names. Translate only UI chrome, status, actions, and generic transit words.

## App Store / ASO

ASO and app-marketing work uses the `appeeky/aso-skills` skill suite (installed in `~/.cursor/skills` and `~/.agents/skills`). The foundation context lives at `docs/app-store/app-marketing-context.md`; store copy lives under `docs/app-store/`.
