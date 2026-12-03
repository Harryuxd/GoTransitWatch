# Station photograph catalogue

All 71 rail stations in the bundled GO catalogue, plus Pearson Airport for UP Express, have a real, licensed photograph. The station detail page loads these from the app bundle, with no image network request. The three original pilot photographs are retained. Kennedy uses a September 2026 platform view rather than a distant aerial image. Rutherford uses its rebuilt station building rather than the former construction-platform lead image. All 72 crops were visually reviewed on 2026-12-03.

The machine-readable source of truth is `Go Transit-Tracker/Resources/StationPhotos.json`: station code/name, creator, Commons source page, licence and link, original/download URLs, source date/description, dimensions, derivative description and SHA-256. Metadata is loaded once and resolves canonical passenger codes and legacy aliases. Newly discovered stations without a reviewed photograph retain the compact text header. Images are illustrative photographs, not live camera views.

Each station page includes the photographer credit linked to the original Commons file page and a link to that photograph’s licence. JPEG resizing/compression and the display crop/feather are modifications. Share-alike photographs and their derivatives retain the respective version of CC BY-SA recorded below; photographs do not relicense the app code. Public-domain/CC0 images are credited too.

Total bundled JPEG data: 24.2 MiB. Maximum dimension: 1,280 pixels.

Run `python3 scripts/check-station-photos.py` to verify complete catalogue coverage, exact file hashes, JPEG dimensions, asset entries, and attribution. iOS tests separately verify that every bundled rail/UP station resolves to an image in the built app.

| Code | Station | Photographer / source | Licence |
| --- | --- | --- | --- |
| UN | Union Station GO | [Doug Letterman from Brooklyn, NY](https://commons.wikimedia.org/wiki/File:Union_Station_on_Front_Street.jpg) | [CC BY 2.0](https://creativecommons.org/licenses/by/2.0) |
| EX | Exhibition GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Exhibition_Station_in_Toronto%2C_October_26_2026_(02).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MI | Mimico GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Platforms_at_Mimico_GO_Station%2C_May_16_2026.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| LO | Long Branch GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Long_Branch_GO_Station%2C_May_16_2026.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| PO | Port Credit GO | [AmirSyed](https://commons.wikimedia.org/wiki/File:Port_Credit_Go.jpg) | [CC BY 3.0](https://creativecommons.org/licenses/by/3.0) |
| CL | Clarkson GO | [Chris Woodrich](https://commons.wikimedia.org/wiki/File:Clarkson_GO_Station%2C_Mississauga%2C_Ontario%2C_2025-08-25_02.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| OA | Oakville GO | [Whpq](https://commons.wikimedia.org/wiki/File:OakvilleGOStation.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| BO | Bronte GO | [Whpq](https://commons.wikimedia.org/wiki/File:BronteGOStation.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| AP | Appleby GO | [Northwest](https://commons.wikimedia.org/wiki/File:Appleby_GO_station_(20220102_210934399_2.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| BU | Burlington GO | [Canmenwalker](https://commons.wikimedia.org/wiki/File:Burlington_GO_Station_2024.jpg) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0) |
| AL | Aldershot GO | [Whpq](https://commons.wikimedia.org/wiki/File:AldershotGOStation.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| HA | Hamilton GO Centre | [Rick Cordeiro](https://commons.wikimedia.org/wiki/File:HamiltonGoTransitStation.JPG) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| WR | West Harbour GO | [Reaperexpress](https://commons.wikimedia.org/wiki/File:Hamilton_Harbour_Station_-_Main_Entrance.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| CF | Confederation GO | [Pyropylon98](https://commons.wikimedia.org/wiki/File:ConfederationGO-Pltfm1.jpg) | [CC0](https://creativecommons.org/publicdomain/zero/1.0/deed.en) |
| SCTH | St. Catharines GO | [Balcer](https://commons.wikimedia.org/wiki/File:St_Catharines_VIA_Rail_Station_4.jpg) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| NI | Niagara Falls GO | [JustSomePics](https://commons.wikimedia.org/wiki/File:Niagara_Falls_Station_2012_p3.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| DA | Danforth GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Danforth_GO_Station%2C_August_6_2026.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| SC | Scarborough GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Scarborough_GO_Station%2C_June_5_2026.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| EG | Eglinton GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Eglinton_GO_Station%2C_August_30_2025.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| GU | Guildwood GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Guildwood_GO_Station%2C_July_2_2025_(01)_(cropped).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| RO | Rouge Hill GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Rouge_Hill_GO_Station_(10-20-2024-13)_(cropped).jpg) | [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0) |
| PIN | Pickering GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Pickering_GO_Station_Platform%2C_October_3_2026_(02).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| AJ | Ajax GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Ajax_GO_Station%2C_May_12_2025_(01)_(cropped).jpg) | [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0) |
| WH | Whitby GO | [GTD Aquitaine](https://commons.wikimedia.org/wiki/File:Whitby_GO_Station.jpg) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| OS | Durham College Oshawa GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Oshawa_GO_Station%2C_August_19_2026_(01)_(5-3_cropped).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| BL | Bloor GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Bloor_GO_Station_Platform%2C_April_30_2026.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MD | Mount Dennis GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Mount_Dennis_Station_Building%2C_November_16_2025.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| WE | Weston GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Weston_GO_Station%2C_August_19_2026_(01).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| ET | Etobicoke North GO | [Reaperexpress](https://commons.wikimedia.org/wiki/File:Etobino1.JPG) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MA | Malton GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Malton_ON_GO-Transit-Station_2022-02-01_(11).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| BE | Bramalea GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Brampton_ON_Bramalea-GO-Station_2026-08-03_(3).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| BR | Brampton Innovation District GO | [Sikander Iqbal](https://commons.wikimedia.org/wiki/File:Brampton_Innovation_District_GO_Station_-_20240409-104621031.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MO | Mount Pleasant GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Brampton_ON_Mount-Pleasant-GO-Transit-Station_2022-06-08_(5).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| GE | Georgetown GO | [Balcer](https://commons.wikimedia.org/wiki/File:Georgetown_Ontario_Railway_Station_2.jpg) | [CC BY 2.5](https://creativecommons.org/licenses/by/2.5) |
| AC | Acton GO | [Adam Moss](https://commons.wikimedia.org/wiki/File:Acton_Station_-_March_2019.jpg) | [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0) |
| GL | Guelph Central GO | [JustSomePics](https://commons.wikimedia.org/wiki/File:Guelph_Railway_Station_2015.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| KI | Kitchener GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Kitchener_station_wide.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| SF | Stratford GO | [Balcer](https://commons.wikimedia.org/wiki/File:Train_Station_Stratford_1.jpg) | [CC BY 2.5](https://creativecommons.org/licenses/by/2.5) |
| DW | Downsview Park GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Downsview_Park_Station%2C_May_14_2025_(06).jpg) | [CC BY-SA 2.0](https://creativecommons.org/licenses/by-sa/2.0) |
| RU | Rutherford GO | [Reaperexpress](https://commons.wikimedia.org/wiki/File:Rutherford_Stationhouse.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MP | Maple GO | [Reaperexpress](https://commons.wikimedia.org/wiki/File:Maple_Station_building.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| KC | King City GO | [AndroidCat](https://commons.wikimedia.org/wiki/File:KingCityGOStationCrop.jpg) | [CC BY 3.0](https://creativecommons.org/licenses/by/3.0) |
| AU | Aurora GO | [Billgmail](https://commons.wikimedia.org/wiki/File:Aurora_CNR_Station_IDF6500_(8).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| NE | Newmarket GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Newmarket_ON_Newmarket-GO-Station_2024-07-08_(3).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| EA | East Gwillimbury GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:East_Gwillimbury_GO_Station_0512.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| BD | Bradford GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Bradford_GO_Station_0483.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| BA | Barrie South GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Barrie_South_GO_Station_0465.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| AD | Allandale Waterfront GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Allandale_Waterfront_GO_Station_0431.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| OR | Oriole GO | [Sikander Iqbal](https://commons.wikimedia.org/wiki/File:Oriole_Go_Station_(20181011172357).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| OL | Old Cummer GO | [GTD Aquitaine](https://commons.wikimedia.org/wiki/File:Old_Cummer_GO_Station.jpg) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| LA | Langstaff GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:GO_Transit_Langstaff_01.JPG) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| RI | Richmond Hill GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Richmond_Hill_GO_Station_building.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| GO | Gormley GO | [분당선M](https://commons.wikimedia.org/wiki/File:Q5268494_Gormley_GO_A01.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| BM | Bloomington GO | [Reaperexpress](https://commons.wikimedia.org/wiki/File:BloomingtonFront.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| KE | Kennedy GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Kennedy_GO_Station%2C_September_19_2026_(02).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| AG | Agincourt GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Agincourt_GO_Station%2C_April_8_2026_(01).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MK | Milliken GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Milliken_GO_Station%2C_October_25_2025.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| UI | Unionville GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Unionville_GO_Station%2C_October_25_2025.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| CE | Centennial GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Centennial_GO_Station_0141.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| MR | Markham GO | [Oaktree b](https://commons.wikimedia.org/wiki/File:Markham_GO_from_trackside.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| MJ | Mount Joy GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Mount_Joy_GO_Station_0153.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| ST | Stouffville GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Stouffville_GO_Station_0157.JPG) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| LI | Old Elm GO | [Dillan Payne](https://commons.wikimedia.org/wiki/File:Old_Elm_GO_Station%2C_April_25_2026_(02).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| KP | Kipling GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Etobicoke_ON_Kipling-GO-Transit-Station_2022-06-13_(3).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| DI | Dixie GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Mississauga_ON_Dixie-GO-Transit-Station_2025-07-22_(2).jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| CO | Cooksville GO | [Canmenwalker](https://commons.wikimedia.org/wiki/File:Cooksville_GO_Station_2021.jpg) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0) |
| ER | Erindale GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Mississauga_ON_Erindale-GO-Transit-Station_2025-09-02.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| SR | Streetsville GO | [AmirSyed](https://commons.wikimedia.org/wiki/File:Streetsville_Go_3.jpg) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0) |
| ME | Meadowvale GO | [Franje](https://commons.wikimedia.org/wiki/File:Meadowvale_GO_Station_building.jpg) | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0) |
| LS | Lisgar GO | [Milan Suvajac](https://commons.wikimedia.org/wiki/File:Mississauga_ON_Lisgar-GO-Transit-Station_2026-04-06.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
| ML | Milton GO | [Secondarywaltz](https://commons.wikimedia.org/wiki/File:Moon_over_Milton_GO_Station.JPG) | [Public domain](https://creativecommons.org/publicdomain/mark/1.0/) |
| PA | Pearson Airport | [JPark99](https://commons.wikimedia.org/wiki/File:Terminal1Station.jpg) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0) |
