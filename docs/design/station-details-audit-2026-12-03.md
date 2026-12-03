# Station details audit — 2026-12-03

Checked at 2026-12-03T14:48:44.339039+00:00. Scope: all 71 bundled GO rail catalogue entries plus Pearson Airport for UP Express. This checks published station information, not physical availability or service operations.

All 72 entries resolve to a page with a matching station code, station name, address and facilities object. Durham College Oshawa’s Station Details page returns a 200 loading shell; its official Facilities tab returns the complete station record. The native fetch now uses that tab only when the first response lacks valid station data. It never accepts another station’s facilities.

The audit also found 48 stations where the basic shelter flag hid the more specific heated-shelter label. The merged list now retains “Heated shelter” without adding a duplicate generic shelter row. The accessibility flag exposed on Oshawa’s facilities tab now uses the existing localized Accessible label and wheelchair icon.

Counts below are source-published fields. “Merged” coalesces overlapping GTFS shelter/washroom/bike/bench flags with the website facilities. It is not a guarantee that the facility is currently working; service notices remain separate. Stratford’s published facilities flags are all false, so no extra amenities are invented. Five items display initially when available; View more appears only above five.

Re-run: `python3 scripts/audit-station-details.py --output /tmp/station-audit`. Public source snapshots are saved in `Go Transit-TrackerTests/TestFixtures/station_details_network_2026_12_03.json` and exercised by the native Swift parser and merge tests. Photo coverage/hashes are checked separately with `python3 scripts/check-station-photos.py`.

| Code | Station | Website flags | Basic feed | Merged | Parking lots | Source |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| UN | Union Station GO | 13 | 3 | 13 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/un/station-details) |
| EX | Exhibition GO | 7 | 2 | 7 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/ex/station-details) |
| MI | Mimico GO | 9 | 3 | 9 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/mi/station-details) |
| LO | Long Branch GO | 10 | 3 | 9 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/lo/station-details) |
| PO | Port Credit GO | 13 | 4 | 13 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/po/station-details) |
| CL | Clarkson GO | 13 | 3 | 12 | 4 | [Station details](https://www.gotransit.com/en/find-a-station/cl/station-details) |
| OA | Oakville GO | 15 | 3 | 14 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/oa/station-details) |
| BO | Bronte GO | 12 | 3 | 11 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/bo/station-details) |
| AP | Appleby GO | 12 | 3 | 11 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/ap/station-details) |
| BU | Burlington GO | 11 | 3 | 11 | 4 | [Station details](https://www.gotransit.com/en/find-a-station/bu/station-details) |
| AL | Aldershot GO | 13 | 3 | 13 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/al/station-details) |
| HA | Hamilton GO Centre | 11 | 4 | 11 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/ha/station-details) |
| WR | West Harbour GO | 11 | 2 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/wr/station-details) |
| CF | Confederation GO | 7 | 2 | 7 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/cf/station-details) |
| SCTH | St. Catharines GO | 4 | 2 | 4 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/scth/station-details) |
| NI | Niagara Falls GO | 7 | 2 | 7 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/ni/station-details) |
| DA | Danforth GO | 9 | 3 | 9 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/da/station-details) |
| SC | Scarborough GO | 13 | 3 | 12 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/sc/station-details) |
| EG | Eglinton GO | 14 | 3 | 13 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/eg/station-details) |
| GU | Guildwood GO | 14 | 3 | 13 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/gu/station-details) |
| RO | Rouge Hill GO | 13 | 3 | 12 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/ro/station-details) |
| PIN | Pickering GO | 13 | 3 | 13 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/pin/station-details) |
| AJ | Ajax GO | 13 | 3 | 12 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/aj/station-details) |
| WH | Whitby GO | 13 | 3 | 13 | 4 | [Station details](https://www.gotransit.com/en/find-a-station/wh/station-details) |
| OS | Durham College Oshawa GO | 13 | 3 | 13 | 1 | [Facilities fallback](https://www.gotransit.com/en/find-a-station/os/facilities-services-fare-sales) |
| BL | Bloor GO | 12 | 3 | 11 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/bl/station-details) |
| MD | Mount Dennis GO | 8 | 4 | 8 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/md/station-details) |
| WE | Weston GO | 16 | 4 | 15 | 4 | [Station details](https://www.gotransit.com/en/find-a-station/we/station-details) |
| ET | Etobicoke North GO | 11 | 3 | 10 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/et/station-details) |
| MA | Malton GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ma/station-details) |
| BE | Bramalea GO | 14 | 4 | 14 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/be/station-details) |
| BR | Brampton Innovation District GO | 15 | 3 | 15 | 4 | [Station details](https://www.gotransit.com/en/find-a-station/br/station-details) |
| MO | Mount Pleasant GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/mo/station-details) |
| GE | Georgetown GO | 14 | 3 | 13 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/ge/station-details) |
| AC | Acton GO | 8 | 3 | 7 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ac/station-details) |
| GL | Guelph Central GO | 10 | 2 | 9 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/gl/station-details) |
| KI | Kitchener GO | 10 | 3 | 9 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/ki/station-details) |
| SF | Stratford GO | 0 | 0 | 0 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/sf/station-details) |
| DW | Downsview Park GO | 11 | 3 | 10 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/dw/station-details) |
| RU | Rutherford GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ru/station-details) |
| MP | Maple GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/mp/station-details) |
| KC | King City GO | 13 | 3 | 12 | 5 | [Station details](https://www.gotransit.com/en/find-a-station/kc/station-details) |
| AU | Aurora GO | 13 | 3 | 12 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/au/station-details) |
| NE | Newmarket GO | 11 | 2 | 10 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ne/station-details) |
| EA | East Gwillimbury GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ea/station-details) |
| BD | Bradford GO | 11 | 2 | 10 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/bd/station-details) |
| BA | Barrie South GO | 12 | 3 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ba/station-details) |
| AD | Allandale Waterfront GO | 10 | 2 | 9 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/ad/station-details) |
| OR | Oriole GO | 6 | 2 | 6 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/or/station-details) |
| OL | Old Cummer GO | 12 | 3 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ol/station-details) |
| LA | Langstaff GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/la/station-details) |
| RI | Richmond Hill GO | 12 | 3 | 11 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/ri/station-details) |
| GO | Gormley GO | 10 | 2 | 9 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/go/station-details) |
| BM | Bloomington GO | 10 | 4 | 9 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/bm/station-details) |
| KE | Kennedy GO | 11 | 4 | 10 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/ke/station-details) |
| AG | Agincourt GO | 10 | 3 | 9 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ag/station-details) |
| MK | Milliken GO | 12 | 3 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/mk/station-details) |
| UI | Unionville GO | 13 | 4 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ui/station-details) |
| CE | Centennial GO | 7 | 2 | 6 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ce/station-details) |
| MR | Markham GO | 10 | 3 | 9 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/mr/station-details) |
| MJ | Mount Joy GO | 13 | 4 | 12 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/mj/station-details) |
| ST | Stouffville GO | 9 | 2 | 8 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/st/station-details) |
| LI | Old Elm GO | 8 | 2 | 7 | 3 | [Station details](https://www.gotransit.com/en/find-a-station/li/station-details) |
| KP | Kipling GO | 8 | 2 | 8 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/kp/station-details) |
| DI | Dixie GO | 12 | 3 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/di/station-details) |
| CO | Cooksville GO | 12 | 3 | 12 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/co/station-details) |
| ER | Erindale GO | 12 | 3 | 11 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/er/station-details) |
| SR | Streetsville GO | 13 | 3 | 12 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/sr/station-details) |
| ME | Meadowvale GO | 12 | 3 | 11 | 2 | [Station details](https://www.gotransit.com/en/find-a-station/me/station-details) |
| LS | Lisgar GO | 11 | 2 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ls/station-details) |
| ML | Milton GO | 11 | 3 | 11 | 1 | [Station details](https://www.gotransit.com/en/find-a-station/ml/station-details) |
| PA | Pearson Airport (UP Express) | 6 | 2 | 6 | 0 | [Station details](https://www.gotransit.com/en/find-a-station/pa/station-details) |
