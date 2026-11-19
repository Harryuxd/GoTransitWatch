# Accessibility audit: dark-mode contrast and onboarding
**Standard:** WCAG 2.1 AA | **Date:** 2026-11-18 | **Build:** release/testflight-1.2

Contrast ratios were calculated from `GoTransitTrackerWidgets/Media.xcassets`. The catalog is shared by the app and the widgets. Dark backgrounds are sheet `#231F20` and card `#2C2829`. Light backgrounds are white.

### Summary
**Issues found:** 12 | **Fixed:** 12 (one light-mode item turned out not to apply)

### Colour contrast: dark mode
| Element | Foreground | Background | Before | After | Required | Pass? |
|---|---|---|---|---|---|---|
| Primary text | `ThemePrimaryText` white | card | 14.6:1 | — | 4.5:1 | ✅ |
| Secondary text | `ThemeSecondaryText` white 60% | card | 6.2:1 | — | 4.5:1 | ✅ |
| Tertiary text | `ThemeTertiaryText` white 42% → 52% | card | 3.83:1 | 5.06:1 | 4.5:1 | ✅ fixed |
| Late / delay text | `StatusLate` `#D2453A` → new `StatusLateText` `#FF6B5E` (dark only) | card | 3.23:1 | 5.21:1 | 4.5:1 | ✅ fixed |
| On-time text | `StatusOnTime` `#1E9E4A` → `#2DB85E` (dark only) | card | 4.19:1 | 5.64:1 | 4.5:1 | ✅ fixed |
| Express, accent, on-accent | `ServiceExpress`, `ThemeAccent`, `ThemeOnAccent` | card / accent | 6.0–10.5:1 | — | 4.5:1 | ✅ |
| Station Performance captions | `p.primary` 45% / 40% → 60% | card | 4.18 / 3.61:1 | 6.22:1 | 4.5:1 | ✅ fixed |
| Alert row timestamps & labels | `paper` 38% / 45% → `ShellTheme.secondaryText` | sheet | 3.3 / 4.38:1 | 6.68:1 | 4.5:1 | ✅ fixed |
| Card border | white 10% | sheet | 1.35:1 | — | 3:1 for controls | ⚠️ decorative only |

`StatusLate` (the fill) keeps its original red. White badge text on it, such as the unread alert count and the widget's Delayed pill, stays at 4.5:1. Only text uses the lighter `StatusLateText`, through `ShellTheme.late`. `ShellTheme.lateFill` is the solid fill.

### Colour contrast: light mode
| Element | Foreground | Ratio on white (before → after) | Required | Pass? |
|---|---|---|---|---|
| Tertiary text | `ThemeTertiaryText` `#8E8E93` → `#6E6E73` | 3.26 → 5.07:1 | 4.5:1 | ✅ fixed |
| On-time text | `StatusOnTime` `#1E9E4A` → `#15803D` | 3.47 → 5.02:1 | 4.5:1 | ✅ fixed |
| Express label | `ServiceExpress` `#C9A227` → `#8A6A00` | 2.42 → 5.07:1 | 4.5:1 | ✅ fixed |
| Warning triangle icons | `StatusWarning` `#FFB020` → new `StatusWarningIcon` `#C88200` | 1.83 → 3.16:1 | 3:1 (icon) | ✅ fixed |
| Late text | `StatusLate` `#D2453A` | 4.51:1 | 4.5:1 | ✅ |
| Cancelled | `StatusCancelled` | — | — | n/a: only used for clock times on dark surfaces |

Only the light values changed; dark values are the ones from the dark-mode pass. Warning *fills* (banner tints, alert backgrounds) keep `StatusWarning` and `AlertAmber`. The pre-iOS 26 "next service day" button now sits on lime, because dark text on the darker green would have dropped below 4.5:1.

### Onboarding (forced light)
| # | Issue | WCAG | Severity | Fix |
|---|---|---|---|---|
| 1 | Search placeholder, empty-state and Union caption text at `paper` 45–65% | 1.4.3 | 🟡 Major | Raised to 70% |
| 2 | Unselected station chip border at 18% was the only sign of a control | 1.4.11 | 🟡 Major | Raised to 35% |
| 3 | Station chips were about 37pt tall | 2.5.5 | 🟢 Minor | `minHeight: 44` |
| 4 | Line checkbox had no partial state, and VoiceOver didn't say how much of a line was picked | 4.1.2 | 🟡 Major | Dash icon for partial; `accessibilityValue` "3 of 12 stations selected" |
| 5 | Continue was disabled even though the step is optional | 3.3.2 | 🟢 Minor | Always on; Skip for now underneath |

### Other changes this round
- Privacy and Terms: the support email is a real `mailto:` link, dark green and underlined (about 7:1 on white).
- The new map Settings button and the Direct trips only switch have VoiceOver labels ("Settings", "Direct trips only" with a hint).

### Follow-ups
1. **Manual pass with VoiceOver and Dynamic Type at XXL** on onboarding and Search, to check layout and reading order.
2. **Check the brand colours with the designers**: on-time green, express gold and the warning amber are darker in light mode.
