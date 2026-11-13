# StationSearchModal specification

## Overview
Target: site/web/stations/search-modal.js and search-modal.css (only these two files).
Screenshot: docs/design-references/flighty-com-bb03749e/airports-022a2176/search-modal-desktop.png and search-modal-mobile.png.
Interaction: click / Cmd+K opens a centered modal; keyboard filtering and station navigation.
Existing static website remains in place. Keep the app palette and larger type already requested.

## DOM and computed source styles
Flighty trigger is a real button with aria-haspopup=dialog; child is rounded search pill.
Dialog wrapper: fixed, left/top 50%, max-width580px, width100%, padding24px, translated -50%/-50%, margin-top -32px, z-index90.
Inner panel desktop width532px, observed height441.5px, background rgb(255,255,255), radius20px, overflow hidden.
Mobile390 viewport: panel width342px, height441.5px, x24px, y169.25px; wrapper full390px.
Dialog transition: 150ms cubic-bezier(.4,0,.2,1), scale .9/opacity0 on enter/exit to scale1/opacity1.
Layered shadow: border 1px black6%; shadows 0 1px 1px .5px black6%, 0 3px 3px 1.5px black6%, 0 6px 6px -3px black6%, 0 12px 12px -6px black6%, 0 24px 24px -12px black6%.
Source typography Inter/rounded family, 16px base/24px line-height; adapt to site Inter/system stack and rem units, 16px input, 16px name,14px supporting copy. Keep targets44px.
Source backdrop visibly white/faded, not dark: use white 75% overlay with subtle blur2px. App foreground #111114, secondary #6c6c70, focusgreen #3e8314, lime #b6dc79.
Panel header input search icon and circular close button; border below header. Results scroll within panel. Rows have left icon, station code, station name, secondary line names. Source country flags become our own app GO line mark, never airport imagery.

## Behavior and implementation contract
Export mountStationSearch(trigger, stations): returns {destroy()}.
Trigger will be a button #station-search with .search-box; caller passes catalog array with code,name,lines.
Use native dialog.showModal for focus containment and inert background. Own scroll lock preserving original document styles, restore on close/destroy. Close button, outside click, Escape all close and restore trigger focus. Cmd/Ctrl+K toggles open from anywhere (ignore other active dialogs).
Empty search shows all GO stations, Union first then alphabetic. Queries case/accent insensitive across name, code and line names. Do not filter the directory on typing: result selection navigates to the durable station URL using stationPath from station-routes.js. Use textContent safe DOM.
Use createLineBadge from app-chips.js for first line; render station code separately in fixed column and station name + line names. Arrows move through result anchors, Enter selects current/first, Escape closes. No matches displays a clear message and clear search control.
Source entry motion150ms; include prefers-reduced-motion no transform/animation. Use existing createIcon from icons.js for search/close, or inline same official paths; no new dependencies.
Do not modify other files; root agent integrates header and removes old search listeners.

## Responsive states
Desktop1440: centered panel max532px inner width, viewport padding24. Tablet768 same. Mobile390 inner342px and max-height calc(100dvh - 96px); results scroll, input stays visible when keyboard reduces visual viewport. At320 no horizontal overflow.
Loading: catalog passed after fetch; trigger may open empty state then existing content? Caller mounts only once catalog ready; avoid falsely showing missing stations.
Hover/focus result pale app canvas, selected row lime-tinted; close hover contrast remains strong.
N/A assets: no source airport assets; reuse own GO mark and Font Awesome assets already hosted.
