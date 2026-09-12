# Design system

## Sources

| Source | Status |
|--------|--------|
| Figma | **UNKNOWN** — no linked Figma file or library in repo |
| Storybook | None |
| Repository | Code-owned UI in `Go Transit-Tracker/` |
| Tokens / theme | `Support/FlightyTheme.swift` |
| Brand logos | `Support/BrandLogos.swift` + `Assets.xcassets` |
| External refs | Mobbin (search URLs via `.cursor/rules/mobbin-urls.mdc`); iOS HIG / SwiftUI design skills available globally |
| Legal / marketing web | `legal-site/` (separate from in-app chrome) |

## Source of truth

**KNOWN:** **In-app SwiftUI + `FlightyTheme`** owns components, spacing, type, and dark canvas for the product UI.

- Canvas: charcoal `#231F20` (`ink`); elevated `#2C2829`
- Accent: lime `#B6DC79`
- Type: white / paper
- UP Express: brand blue `#0075D2`
- Official GO **line hex** values stay on badges, map polylines, and filter chips (not replaced by lime)
- Layout tokens: horizontal padding 20, section spacing 24, card radius 20, inner spacing 12
- Preferred color scheme: dark (onboarding forces dark)

## Working rules

1. Reuse `FlightyTheme` fonts/helpers (countdown, delay/early labels, duration, ride summary, line chip titles) before inventing new copy patterns.
2. Prefer existing cards/hub patterns in `Views/Departures/`, `Views/Map/`, `Views/UP/`, widgets — experimental departures variants (`BentoGrid*`, `MetroSchematic*`, `ModernCard*`, `SolariBoard*`) are prototypes; don’t assume they are production shell unless wired in navigation.
3. Rider-facing language: station names first; line codes secondary; plain “line” names when filtering.
4. Pro features stay gated consistently with EntitlementManager / paywall — don’t surface platform/track/widget affordances as free if gated.
5. Respect Reduce Motion where animation is decorative.
6. No new design-system package; contribute by editing shared theme/components in Support + Shared views.

## Known gaps

- No Figma/Storybook source-of-truth for designers outside Xcode
- Station picker still line-code heavy for novices (**KNOWN** product gap in `memory.md`)
- Mixed maturity of accessibility labeling across screens
- Multiple departures visual experiments may diverge from the live Trips UI — confirm which surface is shipping before critiquing or extending
