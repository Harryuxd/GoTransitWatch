# Design Tokens — `https://flighty.com/` (`root-8a5edab2`)

## Colors (from `getComputedStyle`)
- **Light Surface Background:** `#FFFFFF` (`rgb(255, 255, 255)`)
- **Dark Surface Background:** `#05010D` (`rgb(5, 1, 13)`)
- **Announcement Banner Gradient:** `linear-gradient(90deg, #0E1B4D 0%, #1F2FE0 50%, #0E1B4D 100%)`
- **Navbar Pill (Light Top):** `rgba(10, 10, 10, 0.035)`
- **Navbar Pill (Light Scrolled):** `rgba(255, 255, 255, 0.86)` with `1px solid rgba(0, 0, 0, 0.06)` and `0 8px 32px rgba(0, 0, 0, 0.08)`
- **Navbar Pill (Dark Scrolled):** `rgba(20, 16, 32, 0.82)` with `1px solid rgba(255, 255, 255, 0.12)`
- **Hero Segmented Dock:** `rgba(0, 0, 0, 0.85)` with `backdrop-filter: blur(16px)`
- **Hero Active Tab Pill:** `#FFE600` (yellow highlight), text `#000000`
- **Hero Inactive Tab Text:** `rgb(201, 201, 201)`
- **Primary Text (Light):** `#000000` (`rgb(0, 0, 0)`)
- **Secondary Text (Light):** `rgba(0, 0, 0, 0.65)` / `rgba(0, 0, 0, 0.55)`
- **Primary Text (Dark):** `#FFFFFF` (`rgb(255, 255, 255)`)
- **Secondary Text (Dark):** `rgba(255, 255, 255, 0.8)` / `rgba(255, 255, 255, 0.6)`
- **Friends Section Card Surface:** `#F2F7F4`, heading `#002111`, body `#415249`, accent `#08A85B` (`rgb(8, 168, 91)`)
- **Passport / Wrapped Section Surface:** `#FAFAFA` (`rgb(250, 250, 250)`), heading `#0D0021` (`rgb(13, 0, 33)`), body `#383145` (`rgb(56, 49, 69)`), dark gradient card `linear-gradient(180deg, #120036 0%, #250160 100%)`
- **Press Hover Quote Fills:** `#FFFFFF`, `#C91A1A`, `#032AFF`, `#0A8935`, `#5200FF`
- **Action Pill Blue (`Go Live`):** `#007BFF` (`rgb(0, 123, 255)`)
- **GO Brand Green Accent:** `#00853E` / `#08A85B`

## Typography
- **Primary Sans:** `-apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "Inter", sans-serif`
- **Editorial Serif Accent:** `"EB Garamond", Georgia, serif` (italic `700`/`800`)
- **Hero H1:** `65px` (`clamp(42px, 5.2vw, 65px)`), weight `700`, line-height `1.08`, letter-spacing `-0.03em`
- **Section H2:** `56px` (`clamp(36px, 4.4vw, 56px)`), weight `700`, line-height `1.06`, letter-spacing `-0.028em`
- **Subsection H3:** `44px`–`48px` (`clamp(30px, 3.6vw, 48px)`), weight `700`, line-height `1.1`, letter-spacing `-0.025em`
- **Card Feature Title:** `32px`–`36px`, weight `600`, line-height `1.15`, letter-spacing `-0.02em`
- **Section Lead Copy:** `22px`, weight `500`, line-height `1.45`
- **Hero Lead Copy:** `17px`, weight `500`, line-height `1.5`
- **Card Body Copy:** `16px`, weight `500`, line-height `1.5` (with bold `600` inline lead-in sentence)
- **Pill / Nav / Badge Labels:** `13px`–`15px`, weight `600`

## Spacing & Radii
- **Main Container Width:** `1000px` (`padding: 0 24px` on mobile/tablet)
- **Testimonials Container Width:** `1400px` (`4 × 331px` columns, `20px` gap)
- **Bento Grid Gap:** `32px` between `484px` cards (`484 + 32 + 484 = 1000px`)
- **Card Border Radius:** `20px`–`24px` (Bento cards), `16px` (Notification cards), `12px` (Testimonial cards), `9999px` (Pills & Nav)
