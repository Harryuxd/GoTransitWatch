# GO stations adaptation
Source https://flighty.com/airports → /stations/ on gotransitwatch.ca.
App root: repository root. Site key flighty-com-bb03749e; page key airports-022a2176.
User explicitly approved adapting the workflow to existing static HTML/CSS/JS; no Next scaffold.
Existing pages, global styles, previous research remain intact. New files only under site/web/stations/, live-activity-server API/libs, and these research namespaces; homepage gets one navigation link.
Research root docs/research/flighty-com-bb03749e/airports-022a2176/.
Screenshots docs/design-references/flighty-com-bb03749e/airports-022a2176/.
Component and asset roots adapted to site/web/stations/; existing app logo reused. No Flighty branding or proprietary fonts copied into product.
New public /api/stations API independent of rider session storage. Current mode + seven-day observed station-stop history. No raw diagnostic publication or user tracking.
Source map Apple MapKit is adapted to an original geographic GO rail SVG; table aesthetics retained.
