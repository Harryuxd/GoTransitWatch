# Station detail adaptation
Source https://flighty.com/airports/denver-intl-den → dedicated /stations/<station-name>-<code>/ pages for71GOstations.
Root repository. Site key flighty-com-bb03749e; source page key airports-denver-intl-den-738e0a79.
Static website adaptation previously approved. Existing /stations/index.html remains directory; clicking a station will navigate to its detail route. Existing ?station=BR links redirect to detail route for compatibility.
New source components: site/web/stations/detail.template.html,detail.css,detail.js; generated static station route directories from catalog via scripts/build-station-pages.mjs. Existing Apple map wrapper retained with optional detail fit settings.
No existing station detail route directories found; script must refuse to overwrite unmanaged files. Each generated page records a generator marker and escapes station names. No source/public asset namespaces overwritten.
Keep all marketing/legal/trip/waitlist pages; do not change Live Activity logic. Backend adds station-specific historyDaily only, existing API contract remains intact.
Fonts use existing Inter/systemrounded; no Flighty branding or proprietary assets copied. Existing GO logo reused.
