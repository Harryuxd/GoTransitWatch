# Design

## Context

See proposal.md — Why. Today `ShellAddRouteFlow` branches on `AppSettings.usesPlacesSearchDesign`, which is DEBUG-only (`#else false`), plus a Settings → Developer toggle (`debugPlacesSearchDesign`) and a `Keys.debugPlacesSearchDesign` UserDefaults entry with a decode/migration line. RAPTOR planning is already unconditional in Release (`plansWithRaptor`). The old flow and the new places flow currently coexist behind the gate.

## Goals / Non-Goals

**Goals**
- One always-on RAPTOR places search surface, identical in Debug and Release.
- Remove the gate, the Developer toggle, and the old flow as dead code (user chose full removal, not a hidden fallback).

**Non-Goals**
- No change to RAPTOR, progressive publishing, the time budget, result states, or Free/Pro gating.
- Not touching the separate trip-detail / tab-switch performance work (changes B and C).

## Decisions

- **Full deletion over a flipped default.** Keeping the old flow as a Release fallback leaves two code paths to maintain and re-introduces the drift that hid the new UI. Delete the branch and make the places flow unconditional. _Alternative considered:_ set `#else true`; rejected — leaves dead old-flow code and the toggle.
- **Treat the stored `settings.debugPlacesSearchDesign` key as dead, don't migrate its value.** Since there is only one UI now, the stored preference is meaningless. Stop reading it; leave the orphaned key untouched on disk (cheap, no migration pass) rather than actively clearing it. _Alternative:_ delete the key on launch; rejected as unnecessary churn for a boolean.
- **Remove in dependency order to keep the build green at each step:** (1) make `ShellAddRouteFlow` use the places flow unconditionally and drop the branch/`onChange` reset; (2) remove the SettingsView toggle row; (3) remove the `AppSettings` property/alias/key/decode line; (4) sweep previews/tests/onboarding. Doing AppSettings last avoids compile breaks from readers still referencing the removed symbol.

## Risks / Trade-offs

- [The old flow may own UI or helpers the new flow still calls] → Before deleting, grep for symbols referenced only by the old branch; keep shared helpers, delete only old-exclusive code.
- [A UI/unit test asserts the old design or toggles the gate] → Update or remove those tests in the same change; run the test suite before marking done.
- [Deep links / onboarding hand-offs assume the old entry] → Verify the Search deep link and onboarding "start a search" paths land on the places flow.

## Migration Plan

- No data migration. Orphaned `settings.debugPlacesSearchDesign` UserDefaults key is ignored and harmless.
- Rollback: revert the change; the gate and old flow return. No persisted state depends on this change.
