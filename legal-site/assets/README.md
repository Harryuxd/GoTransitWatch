# GO transit watch · logo assets for Figma

Files in this folder match the app `InterwovenPathMark` used above the Trips switch control and on the legal site header.

## Import into Figma

1. Open Figma → **File → Import** (or drag files onto the canvas).
2. Start with `logo-mark.svg` if you only need the crisscross icon.
3. Use `logo-lockup-horizontal-dark.svg` for the full website header lockup.
4. Use `logo-app-icon-dark.svg` as a square app-icon starting point on ink.

## Brand tokens

| Token | Hex | Usage |
|-------|-----|--------|
| Ink | `#231F20` | App / site background |
| Elevated ink | `#2C2829` | Cards, surfaces |
| Lime | `#B6DC79` | Accent, lower path stroke |
| Paper | `#FFFFFF` | Primary text, upper path stroke |
| Muted paper | `#F4F4F2` | Body text on dark |

## Typography (website)

- Display / wordmark: **Sora** Bold (700), `-3%` letter-spacing
- Body: **Manrope** Medium/Semibold

## Mark geometry

- View box: `96 × 40`
- Lower path (lime): `M0 28.8 L36.5 11.2 L96 28.8`
- Upper path (white): `M0 15.2 L59.5 31.2 L96 12.8`
- Stroke: `3.2`, round caps/joins

## Source in app

SwiftUI: `InterwovenPathMark` in `Go Transit-Tracker/Support/Theme/AppTheme.swift`
