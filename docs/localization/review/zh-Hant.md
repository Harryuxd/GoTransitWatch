# Translation review — zh-Hant

Mark `[x]` in the first column when approved (you may also edit the translation in column 4), then run `node scripts/check-localization.mjs --import-review`.

Pending review: 969

| Approve | Catalog | Source (en) | Translation | Comment |
|---|---|---|---|---|
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " · ~%@ km away" | " · 約 %@ 公里外" | Siri suffix showing distance in kilometres to a station, e.g. ' · ~2.4 km away' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " · ~%lld m away" | " · 約 %lld 公尺外" | Siri suffix showing distance in metres to a station, e.g. ' · ~800 m away' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " in " | " 後（" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " minute" | " 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " minutes" | " 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | " to " | " 至 " | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "(%lld min early)" | "(早 %lld 分鐘)" | Arrival timing note showing minutes early, e.g. '(5 min early)' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "(%lld min late)" | "(晚 %lld 分鐘)" | Arrival timing note showing minutes late, e.g. '(5 min late)' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "(On time)" | "(準點)" | Arrival timing note when the trip is on time |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ · %@ ride" | "%@ · %@ 行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ · heading to pick you up at %@" | "%1$@ · 正前往 %2$@ 接您" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ → %@ at %@." | "%@ → %@ 於 %@。" | Scheduled reminder body with origin, destination, and departure time. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ Alerts" | "%@ 提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ app icon, %@" | "%@ 應用程式圖示，%@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ Assigned" | "已分配 %@" | Notification title when a platform or gate is assigned, e.g. 'Platform 5 Assigned' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ avg" | "平均 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ connection time" | "轉乘時間 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ departures are on time " | "%@ 班次準點 " |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ in your free Pro preview. Ends %@. Subscribe or unlock lifetime to keep Pro features." | "免費 Pro 預覽剩餘 %1$@，%2$@ 結束。訂閱或解鎖終身版以保留 Pro 功能。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ is on: %@" | "%@ 位於：%@" | Siri response listing which GO lines serve a station. Do not translate the station or line names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ line" | "%@ 線" | Appends the word 'line' to a GO line name, e.g. 'Stouffville line'. Do not translate the line name itself. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ Line" | "%@ 線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ loading" | "%@ 載入中" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ minutes" | "%@ 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ to %@" | "%@ 到 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ to %@\nDeparts from %@ at %@." | "%@ 至 %@\n從 %@ 於 %@ 出發。" | Notification body for a platform assignment. Do not translate the line name or station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ towards %@" | "%@ 開往 %@" | Direction filter option with cardinal direction and destination station. Do not translate station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@ wait" | "等候 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@, %@: %lld trips observed, %lld delayed by 3 minutes or more" | "%@，%@：觀測到 %lld 趟，%lld 趟延誤 3 分鐘或以上" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@, locked" | "%@，已鎖定" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@, station details" | "%@，車站詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%@: %lld, reached %@" | "%@：%lld，已到 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld buses" | "%lld 班巴士" | Trip composition label for a trip with multiple bus legs |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld coach train, moving" | "%lld 節編組列車，運行中" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld coach train, stopped" | "%lld 節編組列車，已停" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld coaches" | "%lld 節車廂" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld days" | "%lld 天" | Trip duration in whole days |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld days left" | "剩餘 %lld 天" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld hr" | "%lld 小時" | Short duration in whole hours, e.g. '2 hr' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld hr %lld min" | "%lld 小時 %lld 分鐘" | Short duration in hours and minutes, e.g. '1 hr 20 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld min" | "%lld 分鐘" | Short duration in minutes, e.g. '5 min' Trip duration in minutes, e.g. '45 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld min late" | "晚 %lld 分鐘" | Suffix showing how many minutes late, e.g. '5 min late' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld of %lld" | "%lld / %lld" | Spotlight tour step counter, e.g. '1 of 3' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld of %lld stations selected" | "已選擇 %lld / %lld 個車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld service alerts" | "%lld 則服務警報" | Batched notification title for several service alerts, e.g. '3 service alerts' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld spots" | "%lld 個車位" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld stops" | "%lld 站" | Count of remaining stops on a leg, e.g. '3 stops' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld timed trips · %lld known records" | "%lld 趟計時行程 · %lld 筆已知記錄" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld trains" | "%lld 班列車" | Trip composition label for a trip with multiple train legs |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld transfers" | "%lld 次轉乘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld unread service alerts" | "%lld 則未讀服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld updates" | "%lld 則更新" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lld%% of the time over 30 days" | "30 天內 %lld%% 的時間" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lldhr" | "%lld 小時" | Compact trip duration in whole hours, e.g. '1hr' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "%lldhr %lld min" | "%lld 小時 %lld 分鐘" | Compact trip duration in hours and minutes, e.g. '1hr 5 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "• Plat %@" | "• %@ 月台" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "+%lld more alert%@" | "另有 %lld 則提醒%@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "1 day left" | "剩餘 1 天" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "1 hour" | "1 小時" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "1 hour before" | "提前 1 小時" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "1 transfer" | "1 次轉乘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "5 minutes" | "5 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "5 minutes before" | "提前 5 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "10 minutes" | "10 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "12-hour" | "12 小時制" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "15 minutes" | "15 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "15 minutes before" | "提前 15 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "15 minutes before departure" | "出發前 15 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "24-hour" | "24 小時制" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "30 minutes" | "30 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "30 minutes before" | "提前 30 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "45 minutes" | "45 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "45 minutes before" | "提前 45 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Accessible Trip" | "無障礙行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Active session" | "使用中的工作階段" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Add" | "新增" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Add any train or bus trip to track it here." | "新增任何列車或巴士行程即可在此追蹤。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Add screenshots" | "新增截圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Add to favourite routes" | "加入收藏路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Add to My Trips" | "新增到我的行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Added to " | "已加入 " | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Added to Calendar" | "已加入行事曆" | Confirmation that a trip was added to the system calendar |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Added to My Trips. View trip." | "已新增到我的行程。檢視行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Adding screenshots" | "正在新增截圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Address: %@" | "地址：%@" | Siri response showing the station address |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Advertisement" | "廣告" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "AFFECTED LINES" | "受影響路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Affecting %@" | "影響 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Alert" | "提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Alerts" | "提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Alerts unavailable" | "提醒無法使用" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Alerts when Metrolinx posts an update on a trip you've saved or are tracking." | "當 Metrolinx 對您儲存或追蹤的行程發佈更新時提醒您。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Alerts, unread" | "提醒，未讀" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "All" | "全部" | Union board filter: show all departures |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "All clear" | "一切正常" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "All directions" | "所有方向" | Direction filter option showing all directions |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "ALL ICONS" | "所有圖示" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "All lines" | "所有路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "All systems normal. No active service advisories." | "系統一切正常。目前沒有服務通告。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Amenities: %@" | "設施：%@" | Siri response listing station amenities |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Anything else we should know?" | "還有什麼需要告訴我們的嗎？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "App announcements" | "應用程式公告" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Approaching %@" | "即將抵達 %@" | Notification title when approaching an intermediate stop. Do not translate the stop name. Notification title when approaching the destination station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Apr – May (Spring)" | "4–5月（春季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Are you sure you want to delete \"%@\"? This cannot be undone." | "確定要刪除「%@」嗎？此動作無法復原。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrival" | "抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrival Forecast" | "抵達預測" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrival status is wrong or missing" | "到達狀態錯誤或缺少" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrivals" | "抵達" | Union board direction: trains arriving into Union Station |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived" | "已抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "ARRIVED" | "已抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived at %@ %@. Remember to tap off your PRESTO or card!" | "已抵達 %@ %@。別忘了用 PRESTO 卡刷卡下車！" | Arrival notification body after arriving, no platform. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived early" | "提早到達" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived late" | "延誤到達" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived on %@ at %@ %@. Remember to tap off your PRESTO or card!" | "已抵達 %@，時間 %@ %@。別忘了用 PRESTO 卡刷卡下車！" | Arrival notification body after arriving at a platform/gate. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arrived on Platform 5 at 8:14 AM (2m early). Remember to tap off your PRESTO or card!" | "已抵達 5 號月台，時間 8:14（提前 2 分鐘）。別忘了用 PRESTO 卡刷卡下車！" | Debug arrival notification body sample. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arriving at %@ %@. Remember to tap off your PRESTO or card!" | "即將抵達 %@ %@。別忘了用 PRESTO 卡刷卡下車！" | Arrival notification body while arriving, no platform. Keep 'PRESTO' untranslated. Arrival notification body without platform. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Arriving on %@ at %@ %@. Remember to tap off your PRESTO or card!" | "即將抵達 %@，時間 %@ %@。別忘了用 PRESTO 卡刷卡下車！" | Arrival notification body while arriving at a platform/gate. Keep 'PRESTO' untranslated. Arrival notification body with platform/gate. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Ask the sender to share the trip again." | "請傳送者重新分享該行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "At %@" | "在 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "At or near %@" | "在 %@ 或附近" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "At station" | "已在車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "ATM" | "ATM 提款機" | Station facility chip: ATM |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Automatic (Seasonal)" | "自動（季節）" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Automatically updates your icon to match the season in Ontario." | "自動更新圖示以配合安大略省的季節。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Back" | "返回" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Benches" | "長椅" | Station amenity chip: benches |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bike racks" | "單車架" | Station amenity chip: bike racks |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Board at Brampton Bus Terminal · Nearby" | "在 Brampton Bus Terminal 登車 · 附近" | Note shown on Brampton GO station buses tab. Keep 'Brampton Bus Terminal' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Board direction" | "乘車方向" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Boarding" | "登車中" | Departure status: train is boarding now |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Boarding stop" | "上車站" | Fallback name for the first stop of a leg when no stop name is known |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Boarding, departure and arrival" | "登車、出發和抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus" | "巴士" | Trip composition label for a bus-only trip |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "bus %@" | "巴士 %@" | Named bus route, e.g. 'bus 31'. Do not translate the route code. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus + Train" | "巴士 + 列車" | Trip composition label for a trip that uses both a bus and a train |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus Arrived at %@" | "巴士已抵達 %@" | Notification title when the bus has arrived at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus Boarding at %@" | "巴士在 %@ 登車" | Notification title when the bus is boarding at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus connections" | "巴士接駁" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus Departed" | "巴士已發車" | Notification title when a bus has departed |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus location is wrong" | "巴士位置錯誤" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus route" | "巴士路線" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus Routes" | "巴士路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus stop" | "巴士站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Bus terminal" | "巴士總站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Buses" | "巴士" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Buses are temporarily unavailable. Pull down to retry." | "巴士資訊暫時無法使用。下拉重試。" | Station detail empty state message when bus departures fail to load |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Buy tickets" | "購票" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Buy tickets on GO Transit website" | "在 GO Transit 網站購票" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Calendar access is turned off for %@." | "%@ 的行事曆存取權限已關閉。" | Error when calendar access is disabled. Do not translate the app name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Call GO Transit" | "致電 GO Transit" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Can't confirm your bus" | "無法確認您的巴士" | Notification title when GO Transit is not reporting the tracked bus |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Can't confirm your train" | "無法確認您的列車" | Notification title when GO Transit is not reporting the tracked train |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Cancel" | "取消" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Cancel departure reminder" | "取消出發提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Cancelled" | "已取消" | Departure status: trip is cancelled |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Cannot Track While Offline" | "離線時無法追蹤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "CarPlay is wrong or not updating" | "CarPlay 資訊有誤或未更新" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Carpool" | "共乘停車" | Station facility chip: carpool |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Center on your location" | "定位到您的位置" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Change" | "更改" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Change map layer" | "更改地圖圖層" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Change the day" | "更換日期" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Changed from %@ at %@.\nDeparts at %@ to %@." | "已從 %@ 更改，時間 %@。\n%@ 發車前往 %@。" | Notification body for a platform/gate change. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check active service alerts or delays for a GO Line." | "查看某條 GO Line 的目前服務提醒或延誤。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check Commute" | "查看通勤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check Line Alerts" | "查看路線提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check My Commute" | "查看我的通勤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check next UP Express airport departures between Union and Pearson." | "查看 Union 與 Pearson 之間下一班 UP Express 機場列車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Check the next departure on your saved commute route." | "查看已儲存通勤路線的下一班車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Choose where you're boarding and where you're going." | "選擇您的上車點和目的地。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Choose your plan" | "選擇您的方案" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Clear" | "清除" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Clear History" | "清除歷史" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Clear search" | "清除搜尋" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Close" | "關閉" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Close station details" | "關閉車站詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Close trip details" | "關閉行程詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Close Wrapped" | "關閉 Wrapped" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Completed" | "已完成" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Completed trips from My Trips will appear here." | "我的行程中已完成的行程將顯示於此。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Concourse and street level" | "大堂與地面層" | Reference transit map subtitle: Concourse and street level |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Configured" | "已配置" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Confirmed by GO. Head here." | "GO 已確認，請前往此處。" | Spotlight tour: platform legend for GO-confirmed platform |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Connecting…" | "連線中…" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Contact GO Transit" | "聯絡 GO Transit" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Contactless payment" | "感應式付款" | Station facility chip: contactless payment |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Continue" | "繼續" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Copied" | "已複製" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Copy" | "複製" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Copy Version" | "複製版本" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Could not determine your commute stations. Open %@ to set your route." | "無法確定您的通勤車站。開啟 %@ 設定您的路線。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Could not start tracking: %@" | "無法開始追蹤：%@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't check platform: %@" | "無法查詢月台：%@" | Siri response when the platform lookup fails |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't load alerts: %@" | "無法載入提醒：%@" | Siri response when service alerts fail to load |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't load gotransit.com station page (%@)." | "無法載入 gotransit.com 車站頁面（%@）。" | Siri response when the station page fails to load. Keep 'gotransit.com' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't load live departures: %@" | "無法載入即時出發：%@" | Siri response when live departures fail to load |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't load schedule" | "無法載入時刻表" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't load Union board" | "無法載入 Union 班次表" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't post the arrival notification. Check Diagnostics for details." | "無法發送抵達通知。請查看「診斷」了解詳情。" | Error shown when a debug arrival notification fails to post |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't post the notification. Check Diagnostics for details." | "無法發送通知。請查看「診斷」了解詳情。" | Error shown when a debug notification fails to post |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't send your report. Check your connection and try again." | "無法傳送回報，請檢查網路連線後重試。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Couldn't send your report. Try again or email us instead." | "無法傳送回報，請重試或改用電子郵件聯絡我們。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Current" | "目前" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Current season" | "目前季節" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Dark" | "深色" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Data by data.gotrain.cc" | "資料來自 data.gotrain.cc" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Dec – Mar (Winter)" | "12–3月（冬季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Default" | "預設" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delay or cancellation" | "延誤或取消" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delay updates" | "延誤更新" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delayed" | "延誤" | Departure status: train is behind schedule Trip status when a departure is delayed |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delayed %@" | "延誤 %@" | Trip status when delayed with a raw detail value appended |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delayed %lld min" | "延誤 %lld 分鐘" | Notification title for a delay update, e.g. 'Delayed 5 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delayed +%lld min" | "延誤 +%lld 分鐘" | Trip status with delay amount in minutes, e.g. 'Delayed +2 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delayed 3+ min" | "延誤 3 分鐘以上" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delete" | "刪除" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delete Feature Request?" | "刪除功能請求？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delete Request" | "刪除請求" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Delete trip" | "刪除行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departed" | "已發車" | Departure status: train has already left |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departs %@ from %@" | "%@ 從 %@ 發車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departs at %@" | "%@ 發車" | Reminder body fragment with departure time |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departs in %@" | "%@ 後發車" | Boarding secondary line showing time until departure, e.g. 'Departs in 5 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departs now" | "即將發車" | Boarding secondary line when the train departs within two minutes |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departure or arrival time is wrong" | "發車或到達時間錯誤" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departure status is wrong or missing" | "發車狀態錯誤或缺少" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departure: %@" | "出發：%@" | Calendar note line showing the departure time |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Departures" | "出發" | Union board direction: trains leaving Union Station |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Destination" | "目的地" | Fallback name for the last stop of a leg when no stop name is known |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Destination · %@" | "目的地 · %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Destination stop skipped" | "目的地站已跳過" | Notification title when the rider's destination stop is being skipped |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Detail" | "詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Details" | "詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Details & context" | "詳情與背景" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Direct trip" | "直達行程" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Direct Trip" | "直達行程" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Direct trips only" | "僅直達行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Direction" | "方向" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Done" | "完成" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Drag the sheet down to explore the GO network. Use the controls on the map to recenter." | "向下拖曳面板以瀏覽 GO 網路。使用地圖上的控制項重新置中。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Drag to change the order in the line menu." | "拖曳以更改路線選單中的順序。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "DURATION" | "時長" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "e.g. Add platform walking directions" | "例如：新增前往月台的步行指引" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Each alert separately" | "每則警報單獨通知" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Each bar shows the total trips recorded at this station that day. The highlighted portion counts delayed trips. Zero means no trips were recorded." | "每根長條顯示當天該車站記錄的總行程數。醒目部分代表延誤行程。零表示當天沒有記錄到行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Earlier" | "更早" | Section header for earlier service alerts |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Early" | "提前" | Departure status: train is ahead of schedule Trip status when a departure is ahead of schedule |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Early %lld min" | "提前 %lld 分鐘" | Departure status with early amount, e.g. 'Early 1 min' Trip status with early amount in minutes, e.g. 'Early 2 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Eastbound" | "東行" | Cardinal direction: Eastbound |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Edit Favourites" | "編輯收藏" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Elevators" | "電梯" | Station facility chip: elevators |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Email Instead" | "改用電子郵件" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "En route to %@" | "前往 %@ 途中" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "En route to %@.\nEstimated arrival at %@." | "正前往 %@。\n預計 %@ 抵達。" | Notification body after departure showing destination and estimated arrival. Do not translate the station name. Scheduled departure notification body for a train. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Enable notifications" | "開啟通知" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Enabling notifications…" | "正在開啟通知…" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "End free preview" | "結束免費預覽" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "End free preview?" | "結束免費預覽？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Environment" | "環境" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Event log (newest first)" | "事件記錄（最新優先）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Every departure from Union Station" | "Union Station 的所有出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Every line stops here" | "所有路線都在此停靠" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Expand map" | "展開地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Expected from the schedule. It can still change." | "依時刻表預計，仍可能變動。" | Spotlight tour: platform legend for schedule-based platform |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Explore" | "探索" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Express" | "快線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Fall" | "秋季" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Fare %@" | "票價 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Fare unavailable" | "票價無法提供" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Favourite routes" | "收藏路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Favourite Routes" | "收藏路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Feature title" | "功能標題" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "FEATURES" | "功能" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find a trip" | "尋找行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find Platform" | "尋找月台" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find Route" | "尋找路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find the closest GO Transit station to you." | "尋找離您最近的 GO Transit 車站。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find the departure platform for an upcoming GO train." | "尋找即將發車的 GO 列車的出發月台。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find Train Platform" | "尋找列車月台" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Find your station" | "尋找您的車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Fit the network" | "顯示整個網路" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Food & beverage" | "餐飲" | Station facility chip: food and beverage sales |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "FREE" | "免費" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "From" | "出發" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "From GO's construction notice · Not in the schedule yet, details may change" | "來自 GO 的施工通知 · 尚未列入時刻表，詳情可能變動" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "From station" | "出發車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate" | "登車口" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GATE" | "登車口" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate --" | "登車口 --" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate & status" | "閘口與狀態" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate %@" | "登車口 %@" | Bus gate label, e.g. 'Gate 12' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate Changed: %@" | "登車口已更改：%@" | Notification title when a bus gate changes, e.g. 'Gate Changed: 12' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Gate or bay is wrong or missing" | "閘口或車位錯誤或缺少" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Get delay alerts for what you ride. Each station sits under the lines that stop there." | "為您乘坐的路線取得延誤提醒。每個車站都列在停靠該站的路線下方。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Get GO transit watch Pro" | "取得 GO transit watch Pro" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Get off at %@ next" | "下一站 %@ 下車" | Notification title telling the rider to get off at the named stop next. Do not translate the stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Get Pro" | "取得 Pro" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Get started" | "開始使用" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO bus network" | "GO 巴士網路" | Reference transit map title: GO bus network |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO bus route %@" | "GO 巴士路線 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO further\nwith Pro" | "透過 Pro\n走得更遠" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO isn't reporting the %@ %@ from %@ to %@ right now. It may be cancelled or running off-schedule. Check GO Transit before you head out." | "GO 目前未回報從 %@ 到 %@ 的 %@ %@。它可能已取消或不按時刻運行。出發前請查看 GO Transit。" | Notification body warning the rider that a trip cannot be confirmed. Do not translate the line name or station names. Keep 'GO Transit' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO line" | "GO 路線" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO Line" | "GO 路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO regional overview" | "GO 區域總覽" | Reference transit map title: GO regional overview |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO Station" | "GO 車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO Station Amenities" | "GO 車站設施" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO train network" | "GO 火車網路" | Reference transit map title: GO train network |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO transit watch Pro is required for trip reminders and train tracking." | "行程提醒和列車追蹤需要 GO transit watch Pro。" | Error when a Pro subscription is required. Keep 'GO transit watch Pro' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "GO transit watch Pro Lifetime is active on this Apple Account." | "此 Apple 帳戶已啟用 GO transit watch Pro 終身版。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Got it" | "知道了" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Have an idea to make GO transit watch better? Tap + to propose it!" | "有讓 GO transit watch 更好的想法？點一下 + 提出建議！" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Heated shelter" | "暖氣候車亭" | Station facility chip: heated shelter |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Hide routes panel" | "隱藏路線面板" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Hide stops" | "隱藏站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Hides trips that need a transfer" | "隱藏需要轉乘的行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Hybrid" | "混合" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "I couldn't identify the station. Please check the station name." | "無法辨識該車站。請檢查車站名稱。" | Siri response when the station can't be identified |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "I couldn't match those station codes. Try names like Union or Brampton." | "無法比對這些車站代碼。請嘗試 Union 或 Brampton 等名稱。" | Siri response when station codes can't be matched. Do not translate the station names 'Union' and 'Brampton'. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Important updates about GO transit watch, including outages and maintenance." | "有關 GO transit watch 的重要更新，包括故障和維護。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "In Progress" | "進行中" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Incorrectly showing as cancelled" | "錯誤顯示為已取消" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "iOS notifications" | "iOS 通知" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "It leaves %@ at %@." | "從 %@ 於 %@ 發車。" | Notification body telling the rider the next leg leaves a stop at a time. Do not translate the stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "It leaves %@ soon." | "它很快從 %@ 發車。" | Notification body telling the rider the next leg leaves a stop, time unknown. Do not translate the stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Jun – Aug (Summer)" | "6–8月（夏季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Jun – Sep (Summer)" | "6–9月（夏季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Keep free preview" | "保留免費預覽" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Kiss & Ride" | "臨停接送區" | Station facility chip: Kiss & Ride |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Last updated: November 2026" | "最後更新：2026 年 11 月" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "LAUNCH SALE" | "首發特惠" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Leaves in 15 minutes" | "15 分鐘後發車" | Scheduled reminder title 15 minutes before departure |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Leaves in 15 minutes from Platform %@" | "15 分鐘後從 %@ 號月台發車" | Scheduled reminder title 15 minutes before departure, with platform. Do not translate the platform value. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Lifetime" | "終身版" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Light" | "淺色" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Line" | "路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Line & station service alerts" | "路線和車站服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Line alerts" | "路線提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Line list unavailable for %@." | "無法顯示 %@ 的路線清單。" | Siri response when the line list is unavailable. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Line: %@" | "路線：%@" | Calendar note line showing the GO line name. Do not translate the line name itself. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "LINES" | "路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Lines: %@" | "路線：%@" | Siri label listing the GO lines serving a station. Do not translate the line names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live · Moving" | "即時 · 行駛中" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live · Stopped" | "即時 · 停靠中" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live Activities are unavailable on this device right now." | "此裝置目前無法使用即時動態。" | Error when Live Activities cannot be used on the device |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live Activity" | "即時動態" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live Activity · %@" | "即時動態 · %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live Activity is wrong or stopped updating" | "即時動態有誤或停止更新" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live Activity, widgets & CarPlay" | "即時動態、小工具與 CarPlay" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live board" | "即時班次表" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live board. Every departure from Union Station." | "即時班次表。Union Station 的所有出發班次。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live location unavailable · awaiting a train update" | "即時位置無法使用 · 等待列車更新" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live position" | "即時位置" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live tracking" | "即時追蹤" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live tracking & stops" | "即時追蹤與站點" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live tracking unavailable" | "即時追蹤無法使用" | Departure status: real-time tracking data is not available |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Live train tracking requires GO transit watch Pro. Open %@ to start your trial." | "即時列車追蹤需要 GO transit watch Pro。開啟 %@ 開始試用。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading" | "載入中" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading alerts…" | "正在載入提醒…" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading departures" | "正在載入出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading full schedule…" | "正在載入完整時刻表…" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading map" | "正在載入地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading prices…" | "正在載入價格…" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading recap" | "正在載入回顧" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading schedule" | "正在載入時刻表" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading search" | "正在載入搜尋" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading service alerts" | "正在載入服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading stops" | "正在載入站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Loading suggestions" | "正在載入建議" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Location unavailable. Enable Location Services, or tell me a station name." | "無法取得位置。請啟用定位服務，或告訴我車站名稱。" | Siri response when location is unavailable |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Lower level layout" | "下層平面圖" | Reference transit map subtitle: Lower level layout |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Manage subscription" | "管理訂閱" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Map" | "地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Map layer" | "地圖圖層" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Map Lines" | "地圖路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Map unavailable" | "地圖無法使用" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Metrolinx Service Updates" | "Metrolinx 服務更新" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "More" | "更多" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "More options" | "更多選項" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Most used Union platform: %@ (%lld of %lld departures)" | "最常用的 Union 月台：%@（%lld / %lld 班次）" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "My %@ on GO" | "我在 GO 的 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "My Trips" | "我的行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Near %@" | "靠近 %@" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Nearest GO Station" | "最近的 GO 車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Nearest station" | "最近的車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Never miss your train" | "再也不錯過您的列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Never miss your train. %@" | "再也不錯過您的列車。%@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "New Arrival: %@ %@ (%@)" | "新抵達：%@ %@（%@）" | Notification body for a delay update after departure. Do not translate the station code. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "New Departure: %@ %@ (%@)\nNew Arrival: %@ %@ (%@)" | "新出發：%@ %@（%@）\n新抵達：%@ %@（%@）" | Notification body for a delay update before departure. Do not translate the station codes. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "New installs get full Pro access for the first 30 days automatically, with no signup required. After that, subscribe or buy lifetime to keep Pro features." | "新安裝可在前 30 天自動取得完整 Pro 權限，無需註冊。之後訂閱或購買終身版即可繼續使用 Pro 功能。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next" | "下一步" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next GO Trains" | "下一班 GO 列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next stop is your destination (%@).\nArriving in ~%lld min." | "下一站是您的目的地（%@）。\n約 %lld 分鐘後抵達。" | Notification body when the destination is the next stop, with platform. Do not translate the platform value. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next stop is your destination.\nArriving in ~%lld min." | "下一站是您的目的地。\n約 %lld 分鐘後抵達。" | Notification body when the destination is the next stop |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next stop is your destination. Arriving at %@." | "下一站是您的目的地。%@ 抵達。" | Notification body when the next stop is the final destination, with arrival time |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next stop on the %@." | "%@ 的下一站。" | Notification body naming the GO line of the next stop. Do not translate the line name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next trains" | "下一班列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next trains from %@ to %@: %@." | "從 %@ 到 %@ 的下一班列車：%@。" | Siri response listing the next train departure times. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next trains from a GO station toward your destination (or Union)." | "從某個 GO 車站開往您目的地（或 Union）的下一班列車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "NEXT TRIPS" | "下次行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Next UP Express" | "下一班 UP Express" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No" | "否" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No %@ events captured." | "未擷取 %@ 事件。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No %@ train history in this time range." | "此時間範圍內沒有 %@ 列車歷史記錄。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No %@ trains to show" | "沒有可顯示的 %@ 列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No active service alerts" | "無目前服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No active service alerts at this time" | "目前無服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No active service alerts for %@ right now. Everything is running normally." | "%@ 目前沒有服務提醒。一切運作正常。" | Siri response when there are no service alerts. Do not translate the line or station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No active service alerts right now" | "目前沒有服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No direct trains from %@ to %@ were found for that day. Showing service for %@." | "當天找不到從 %1$@ 到 %2$@ 的直達列車，改顯示 %3$@ 的班次。" | Banner notice when showing service for the next available service date. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No direct trips on this route." | "此路線沒有直達行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No events yet. Start tracking a trip (foreground) or register push, then return here." | "暫無事件。請開始追蹤行程（前景）或註冊推播，然後返回此處。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No events yet. Use the app (open a trip, start tracking), then return here." | "暫無事件。請使用應用程式（開啟行程、開始追蹤），然後返回此處。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No Favourite Routes" | "沒有收藏路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No favourites yet" | "暫無收藏" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No GO buses are due here right now. Nearby stops may have more service." | "此處目前沒有 GO 巴士班次。附近站點可能有更多服務。" | Station detail empty state message when no GO buses are scheduled soon |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No parking/amenity details in our catalog for this stop yet." | "我們的目錄中暫無此站點的停車/設施資訊。" | Siri response when no parking or amenity details are available |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No Past Trips" | "沒有過往行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No platform info" | "無月台資訊" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No requests found" | "找不到請求" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No results for \"%@\"" | "沒有「%@」的結果" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No stations match “%@”" | "沒有符合「%@」的車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No stop-by-stop data available for this trip yet." | "此行程暫無逐站資料。" | Error shown when a trip has no detailed stop timeline yet |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No stops connect directly from %@." | "沒有從 %@ 直達的站點。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No stops match “%@”" | "沒有符合「%@」的站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No stops match your search." | "沒有符合搜尋的站點。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No tracking Live Activity" | "沒有追蹤即時動態" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No trip number available for stop times." | "沒有可用於站點時刻的行程編號。" | Error shown when a trip is missing the trip number needed to load stop times |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No Trips Added" | "未新增行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No trips yet" | "暫無行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No Union arrivals to show" | "沒有可顯示的 Union 抵達班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No Union departures to show" | "沒有可顯示的 Union 出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming departures found from %@ toward %@ right now." | "目前找不到從 %@ 開往 %@ 的即將出發班次。" | Siri response when no departures are found. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming departures found right now." | "目前找不到即將出發的班次。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming departures found toward %@ from %@ right now." | "目前找不到從 %@ 開往 %@ 的即將出發班次。" | Siri response when no departures toward the destination are found. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming direct trains from %@ to %@ today. Next departure is %@ on %@." | "今日已無從 %1$@ 到 %2$@ 的直達列車。下一班為 %4$@ %3$@。" | Banner notice when today's direct trains have ended and next departure is on a later weekday. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming direct trains from %@ to %@ today. Next departure is %@ tomorrow." | "今日已無從 %1$@ 到 %2$@ 的直達列車。下一班為明天 %3$@。" | Banner notice when today's direct trains have ended and next departure is tomorrow. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming direct trains from %@ to %@ today. Tomorrow’s first trains are listed below." | "今日已無從 %1$@ 到 %2$@ 的直達列車。下方列出明天的首班列車。" | Banner notice when showing tomorrow's first trains after today's service has ended. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming trains found from %@ toward %@." | "找不到從 %@ 開往 %@ 的即將到來列車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming trains on this corridor." | "此走廊暫無即將到站列車。" | Empty state title when no trains are scheduled on the selected corridor |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming trips from %@ to %@ today. Next departure is %@ on %@." | "今日已無從 %1$@ 到 %2$@ 的行程。下一班為 %4$@ %3$@。" | Banner notice when today's trips have ended and next departure is on a later weekday. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming trips from %@ to %@ today. Next departure is %@ tomorrow." | "今日已無從 %1$@ 到 %2$@ 的行程。下一班為明天 %3$@。" | Banner notice when today's trips have ended and next departure is tomorrow. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming trips on this route." | "此路線暫無即將出發的行程。" | Empty state title when no trips are scheduled on the selected route |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming UP Express departures found right now." | "目前找不到即將出發的 UP Express 班次。" | Siri response when there are no UP Express departures. Keep 'UP Express' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "No upcoming UP Express trips" | "沒有即將到來的 UP Express 行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Northbound" | "北行" | Cardinal direction: Northbound |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Not announced yet. Check closer to departure." | "尚未公布，請接近發車時查看。" | Spotlight tour: platform legend when platform not yet posted |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Not selected" | "未選取" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Not showing a cancellation" | "未顯示取消" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Not showing a delay" | "未顯示延誤" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Not stopping" | "不停靠" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notification permission denied. Allow alerts in the system prompt, then try again." | "通知權限遭拒。請在系統提示中允許提醒，然後重試。" | Error shown when notification permission is denied during a debug test |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notifications · %@" | "通知 · %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notifications are off for GO transit watch. Enable them in Settings → Notifications." | "GO transit watch 的通知已關閉。請在「設定 → 通知」中開啟。" | Error shown when notifications are disabled. Keep 'GO transit watch' and 'Settings → Notifications' untranslated as they are the app name and iOS path. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notifications are off. Open Settings" | "通知已關閉。開啟「設定」" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notifications are turned off for %@." | "%@ 的通知已關閉。" | Error when notifications are disabled. Do not translate the app name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Notifications aren't available right now." | "通知目前無法使用。" | Error shown when notifications are unavailable |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Now boarding at %@.\nDeparts now." | "正在 %@ 登車。\n即將發車。" | Notification body when boarding is underway at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Number %lld, %@ line, %lld minutes" | "第 %lld 號，%@ 線，%lld 分鐘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Number %lld, %@ to %@, %@, %lld rides" | "第 %lld 號，%@ 到 %@，%@，%lld 次乘坐" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Number %lld, %@, %lld visits" | "第 %lld 號，%@，%lld 次造訪" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Oct – Nov (Fall)" | "10–11月（秋季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Off" | "關" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "OK" | "好" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "On" | "開" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "On Time" | "準點" | Departure status: train is running on schedule |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "One summary per update" | "每次更新一則摘要" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open %@ in Maps" | "在「地圖」中開啟 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open active GO Transit service alerts." | "開啟目前的 GO Transit 服務提醒。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open in Maps" | "在「地圖」中開啟" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open iOS notification settings" | "開啟 iOS 通知設定" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open on gotransit.com" | "在 gotransit.com 上開啟" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open Settings" | "開啟「設定」" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open Settings to turn on" | "開啟「設定」以開啟" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open station in Maps" | "在「地圖」中開啟車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open station page on gotransit.com" | "在 gotransit.com 上開啟車站頁面" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open the app to departures at a specific GO Station." | "開啟應用程式查看特定 GO 車站的出發班次。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open the GO Transit rail network map." | "開啟 GO Transit 鐵路網路地圖。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Open to %@" | "開啟到 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opening %@ departures." | "正在開啟 %@ 的出發班次。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opening GO Transit network map." | "正在開啟 GO Transit 網路地圖。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opening GO Transit service alerts." | "正在開啟 GO Transit 服務提醒。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens GO's construction notice" | "開啟 GO 的施工通知" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens Search to choose a train or bus trip." | "開啟搜尋以選擇列車或巴士行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens station details" | "開啟車站詳情" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens this bus route in Search" | "在搜尋中開啟此巴士路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens tracked trips" | "開啟已追蹤的行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Opens Union departures" | "開啟 Union 出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Optional" | "選填" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Origin · %@" | "起點 · %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Other" | "其他" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Other issue" | "其他問題" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Other options to %@" | "前往 %@ 的其他選擇" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Park & Ride" | "轉乘停車場" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Parking and amenities at a GO station." | "GO 車站的停車和設施。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Parking: %@" | "停車：%@" | Siri response listing parking lots at a station |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Parking: listed in station facilities." | "停車：列在車站設施中。" | Siri response when parking is listed but details are unavailable |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Passing %@" | "途經 %@" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Past" | "過往" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Pay phones" | "公共電話" | Station facility chip: pay phones |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Performance & Stats" | "表現與統計" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Pick different stations" | "選擇其他車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Pick stations or browse popular routes" | "選擇車站或瀏覽熱門路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Planned" | "已規劃" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform" | "月台" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "PLATFORM" | "月台" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform --" | "月台 --" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform & status" | "月台與狀態" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform %@" | "月台 %@" | Train platform label, e.g. 'Platform 5' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform assignments and changes" | "月台分配與變更" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform Changed: %@" | "月台已更改：%@" | Notification title when a train platform changes, e.g. 'Platform Changed: 5' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform colours" | "月台顏色" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform is wrong or missing" | "月台錯誤或缺少" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform numbers for later trains need GO transit watch Pro" | "後續列車的月台號需要 GO transit watch Pro" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Platform Pending (usually posted 10m before)" | "月台待定（通常提前 10 分鐘公布）" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Popular stops" | "熱門站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Preparing for boarding at %@.\nExpected departure in %lld min." | "正在 %@ 準備登車。\n預計 %lld 分鐘後發車。" | Notification body while preparing to board at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "PRESTO reload" | "PRESTO 增值機" | Station facility chip: PRESTO self-serve reload machine |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "PRESTO TVM" | "PRESTO 售票機" | Station facility chip: PRESTO ticket vending machine |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Privacy Policy" | "隱私政策" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Pull down to refresh stop times." | "下拉以重新整理站點時刻。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Rail lines and stations" | "鐵路路線與車站" | Reference transit map subtitle: Rail lines and stations |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reached %@" | "已抵達 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Recent" | "最近" | Section header for recent service alerts |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Refresh the schedule and choose an upcoming trip to add to My Trips." | "重新整理時刻表並選擇一個即將到來的行程新增到我的行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Regional bus routes" | "區域巴士路線" | Reference transit map subtitle: Regional bus routes |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "REMIND" | "提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reminder set for %@ before departure" | "已設定出發前 %@ 提醒" | Confirmation that a reminder was set, e.g. 'Reminder set for 15 minutes before departure' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove ads and unlock platform numbers for every train, favourite routes, train tracking, widgets, and trip reminders. Subscribe yearly or monthly, or unlock lifetime." | "移除廣告並解鎖所有列車的月台號、常用路線、列車追蹤、小工具與行程提醒。可按月、按年訂閱或解鎖終身版。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove ads with Pro" | "使用 Pro 移除廣告" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove from favourite routes" | "從收藏路線中移除" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove screenshot %lld" | "移除截圖 %lld" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove trip" | "移除行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Remove trip from My Trips" | "從我的行程中移除行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Removes this train from Tracked and ends any Live Activity" | "將此列車從「已追蹤」中移除並結束所有即時動態" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Report data issue" | "回報資料問題" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Report Data Issue" | "回報資料問題" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Report not sent" | "回報未送出" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reporting isn't available in this build." | "此版本暫不支援問題回報。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Requires GO transit watch Pro" | "需要 GO transit watch Pro" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Requires Live Activities enabled. Tap any phase, then lock your phone to inspect the Lock Screen card + bottom status strip." | "需要啟用即時動態。點一下任意階段，然後鎖定手機以檢查鎖定畫面卡片和底部狀態列。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reserved parking" | "預留車位" | Station facility chip: reserved parking |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reset" | "重設" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reset app for testing?" | "重設應用程式以進行測試？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Restore purchases" | "回復購買" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Restore Purchases" | "回復購買" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Retry" | "重試" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Retry loading prices" | "重新載入價格" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Retry sync" | "重試同步" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Reverse your commute route origin and destination." | "對調您通勤路線的起點和終點。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Ride · %@" | "乘坐 · %@" | Trip card subtitle with only the ride duration, e.g. 'Ride · 45 min' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Ride %lld stops (%@)" | "乘坐 %lld 站（%@）" | Trip card subtitle with stop count and duration, e.g. 'Ride 6 stops (45 min)' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Route" | "路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "ROUTE" | "路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Route %@ to %@, departs %@" | "路線 %@ 到 %@，%@ 發車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Routes" | "路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Routes & Trains" | "路線和列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Satellite" | "衛星" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Save bus or train trips and complete rides to build your recap. Every journey adds to your routes, trips, stops, and stations." | "儲存巴士或列車行程並完成乘坐以建立您的回顧。每次出行都會計入您的路線、行程、站點和車站。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Save routes for quick access" | "儲存路線以便快速存取" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Saved departures · Pull down to refresh" | "已儲存出發班次 · 下拉重新整理" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Saves this train on Tracked and shows a Live Activity until you arrive" | "將此列車儲存到「已追蹤」並顯示即時動態直到您抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Schedule" | "時刻表" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Schedule unavailable" | "時刻表無法使用" | Error title when the schedule could not be loaded |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Scheduled" | "按計劃" | Departure status shown under a clock time when live tracking is unavailable |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Scheduled Arrival: %@" | "預定抵達：%@" | Scheduled arrival notification title. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Scheduled Bus Departure" | "預定巴士出發" | Notification title for an upcoming scheduled bus departure |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Scheduled departure from %@. Planned arrival at %@ at %@." | "預定從 %@ 出發。計劃在 %@ 於 %@ 抵達。" | Scheduled departure notification body for a bus. Do not translate station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Screenshot %lld" | "截圖 %lld" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search" | "搜尋" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search ideas or suggestions…" | "搜尋想法或建議…" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search stations" | "搜尋車站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search stops & stations" | "搜尋站點與車站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search stops & terminals" | "搜尋站點與總站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Search trains" | "搜尋列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Select at least one issue first" | "請先至少選擇一個問題" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Select what's wrong to help us improve %@. Thanks for your help!" | "選擇哪裡出了問題，幫助我們改進 %@。感謝您的協助！" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Selected" | "已選取" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Send report" | "送出回報" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Send Without Screenshots" | "不含截圖送出" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Sep – Nov (Fall)" | "9–11月（秋季）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Service Alert" | "服務提醒" | Fallback title for a service alert with no title |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Service alert delivery" | "服務提醒推送" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "SERVICE ALERTS" | "服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Service date" | "服務日期" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Service type" | "服務類型" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Set a reminder" | "設定提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Settings" | "設定" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Share image" | "分享圖片" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Share map" | "分享地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Share trip" | "分享行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Shelter" | "候車亭" | Station amenity chip: shelter |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Shelters" | "候車亭" | Station facility chip: shelters |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "shortly" | "即將" | Countdown fallback when the departure is imminent, e.g. 'Departs in shortly' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show %@ %@" | "顯示 %@ %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show %@ trains" | "顯示 %@ 列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show Alerts" | "顯示提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show all %lld planned closures" | "顯示全部 %lld 項計劃關閉" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show fewer" | "顯示較少" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show less" | "收合" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show Service Alerts" | "顯示服務提醒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show Station Departures" | "顯示車站出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show stops" | "顯示站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Show Transit Map" | "顯示交通地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Showing cached station info" | "正在顯示快取的車站資訊" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Showing saved schedule · offline" | "正在顯示已儲存時刻表 · 離線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Shows departures for this trip on Routes" | "在「路線」中顯示此行程的出發班次" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Skip" | "略過" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "SOURCE" | "來源" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Sources: data.gotrain.cc (30-day train history) and the Metrolinx GO feed (live and 7-day stop observations). Counts can differ between sources." | "來源：data.gotrain.cc（30 天列車歷史）和 Metrolinx GO 資料來源（即時及 7 天站點觀測）。不同來源的計數可能有差異。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Southbound" | "南行" | Cardinal direction: Southbound |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Special" | "特殊" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Spring" | "春季" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Start Live Activity tracking for the next train on your commute." | "為您通勤的下一班列車開始即時動態追蹤。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Start typing to search stops" | "開始輸入以搜尋站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Started tracking the %@ train from %@ to %@. Check your Dynamic Island or Lock Screen." | "已開始追蹤從 %@ 到 %@ 的 %@ 列車。請查看您的動態島或鎖定畫面。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Station" | "車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Station amenities" | "車站設施" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Station sections" | "車站分區" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Stations" | "車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Status" | "狀態" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Status: %@" | "狀態：%@" | Calendar note line showing the trip status |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Step %lld of %lld" | "第 %lld 步，共 %lld 步" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Stop-by-stop announcements" | "逐站播報" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "STOPS" | "站點" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Stops are wrong or missing" | "站點錯誤或缺少" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Stops info" | "站點資訊" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Stops skipped on your train" | "您的列車跳過的站點" | Notification title when one or more intermediate stops are skipped |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Submit" | "提交" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Subscribe for %@/month" | "按月訂閱（%@/月）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Subscribe for %@/year" | "按年訂閱（%@/年）" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Subscribe monthly" | "按月訂閱" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Subscribe yearly" | "按年訂閱" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Subscribed" | "已訂閱" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Suggest a Feature" | "建議功能" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Summer" | "夏季" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swap Commute" | "對調通勤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swap Commute Direction" | "對調通勤方向" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swap departure and destination" | "對調出發地和目的地" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swap stations" | "交換車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swapped commute direction. Your route is now %@ to %@." | "已對調通勤方向。您的路線現在是 %@ 到 %@。" | Siri response after swapping the commute direction. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Swipe left on a train to add it. Or tap the train, then tap Add to My Trips." | "在列車上左滑即可新增。或點按列車，再點「新增到我的行程」。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Switches the app icon" | "切換應用程式圖示" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "System" | "跟隨系統" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Take a look" | "看看" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tap the date to see trains for another day, up to two weeks ahead." | "點按日期可查看最多兩週內的其他日期的列車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tap the star on Routes to save one" | "點一下「路線」上的星號即可儲存" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tap the star on Routes to save one." | "點一下「路線」上的星號即可儲存。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tap the star to save this route. Jump back to it from the All lines menu." | "點按星號儲存此路線。可從「所有路線」選單快速返回。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Taxi stand" | "的士站" | Station facility chip: taxi stand |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tell us what you saw at the station or on the board. The more detail, the faster we can fix it." | "告訴我們您在車站或班次表上看到的情況。細節越多，我們修復得越快。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Terms & Support" | "條款與支援" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "That reminder time has already passed." | "該提醒時間已過。" | Error when the chosen reminder time is in the past |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "the %@ train" | "%@ 次列車" | Named train route, e.g. 'the Lakeshore West train'. Do not translate the line name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "The colour shows how sure the platform is." | "顏色表示月台資訊的確定程度。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "The next %@ train to %@ departs from Platform %@ at %@." | "開往 %@ 的下一班 %@ 列車從 %@ 號月台於 %@ 發車。" | Siri response naming the platform for the next train. Do not translate the line name, station name, or platform value. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "The next train from %@ to %@ leaves at %@." | "從 %@ 到 %@ 的下一班列車於 %@ 發車。" | Siri response naming the next train departure time. Do not translate the station names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "The next train to %@ departs at %@. Platform has not been posted yet (usually 10 minutes prior to departure)." | "開往 %@ 的下一班列車於 %@ 發車。月台尚未公布（通常在發車前 10 分鐘）。" | Siri response when the platform is not yet posted. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "The next UP Express to %@ departs %@ at %@ (%@)." | "開往 %@ 的下一班 UP Express 於 %@ %@ 發車（%@）。" | Siri response for the next UP Express departure. Keep 'UP Express' untranslated and do not translate the station/place names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Then walk to %@ for %@ at %@." | "然後步行至 %@ 搭乘 %@，時間 %@。" | Notification body telling the rider to walk to the next boarding stop for the next route at a time. Do not translate stop or route names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Then walk to %@ for %@." | "然後步行至 %@ 搭乘 %@。" | Notification body telling the rider to walk to the next boarding stop for the next route. Do not translate stop or route names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "There are %lld alerts on your favourited lines and stations. Check for delays." | "您收藏的路線與車站有 %lld 則警報。請留意延誤。" | Batched notification body summarising alerts on favourited lines and stations |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "This ends your remaining free Pro access on this installation and cannot be undone. You can keep using the free features or purchase Pro through the App Store. Existing purchases are unaffected." | "這將結束此安裝上剩餘的免費 Pro 權限，且無法復原。您可以繼續使用免費功能，或透過 App Store 購買 Pro。現有購買不受影響。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "This PDF could not be loaded from the app bundle." | "無法從應用程式套件中載入此 PDF。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "This service has already departed." | "此班次已發車。" | Error when trying to set a reminder for a trip that already left |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "This trip has ended" | "此行程已結束" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "This trip link isn’t valid" | "此行程連結無效" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Ticket vending" | "售票機" | Station facility chip: ticket vending machine |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "To" | "抵達" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "to %@" | "往 %@" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "To Pearson Airport" | "前往 Pearson Airport" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "To station" | "抵達車站" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "To Union Station" | "前往 Union Station" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Today" | "今天" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "tomorrow's" | "明天的" | Possessive word for tomorrow in 'See tomorrow's departures' |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Toward %@" | "開往 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Towards %@" | "開往 %@" | Direction filter option towards a destination station. Do not translate station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Track" | "追蹤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Track My Commute" | "追蹤我的通勤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Track this train" | "追蹤此列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Track train" | "追蹤列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Track Train" | "追蹤列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tracked" | "已追蹤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tracked trains" | "已追蹤列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Tracking" | "追蹤中" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train" | "列車" | Union board filter: show train departures only |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train & bus station" | "火車及巴士站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train %@ is running but won’t stop at %@. Open the trip for the full list." | "%@ 次列車正在運行，但不會在 %@ 停靠。開啟行程查看完整清單。" | Notification body when intermediate stops are skipped. Do not translate the train number or stop names. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train %@ isn’t stopping at %@. Check GO before you leave for the station." | "%@ 次列車不在 %@ 停靠。前往車站前請查看 GO。" | Notification body when the boarding stop is skipped. Do not translate the train number or stop name. Keep 'GO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train %@ won’t stop at %@. You may need a different trip to get there." | "%@ 次列車不會在 %@ 停靠。您可能需要搭乘其他行程才能抵達。" | Notification body when the destination stop is skipped. Do not translate the train number or stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train ~%lld min faster" | "火車快約 %lld 分鐘" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train Arrived at %@" | "列車已抵達 %@" | Notification title when the train has arrived at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train Boarding at %@" | "列車在 %@ 登車" | Notification title when the train is boarding at the origin station. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train Departed" | "列車已發車" | Notification title when a train has departed |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train direction" | "列車方向" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "TRAIN LENGTH" | "列車編組" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train line" | "列車路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train Lines" | "列車路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train location is wrong" | "列車位置錯誤" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train position" | "列車位置" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train position · your trip is %@ to %@" | "列車位置 · 您的行程為 %1$@ 至 %2$@" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "TRAIN RELIABILITY" | "列車準點率" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train start time" | "列車始發時間" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train start times · %@" | "列車始發時間 · %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train station" | "火車站" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Train to %@" | "開往 %@ 的列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trains" | "列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trains & buses" | "列車和巴士" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trains and connecting services" | "列車與接駁服務" | Reference transit map subtitle: Trains and connecting services |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transfer at %@" | "在 %@ 轉乘" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transfer to %@" | "轉乘 %@" | Notification title telling the rider to transfer to the next route. Do not translate the route name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transfer to %@ at %@." | "轉乘 %@，於 %@。" | Notification body telling the rider to transfer to the next route at a time. Do not translate the route name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transfer to %@." | "轉乘 %@。" | Notification body telling the rider to transfer to the next route. Do not translate the route name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transfers:" | "轉乘：" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transit" | "大眾運輸" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transit data provided by Metrolinx Open Data. GO Transit schedules, departures, and service information are sourced from Metrolinx APIs." | "交通資料由 Metrolinx Open Data 提供。GO Transit 的時刻表、出發班次和服務資訊來自 Metrolinx API。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Transit maps" | "交通地圖" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trip %@" | "行程 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trip History" | "行程歷史" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trip scope" | "行程範圍" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trip: %@" | "行程：%@" | Calendar note line showing the trip number |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trips" | "行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trips observed each day" | "每天觀測到的行程" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Trips you add to My Trips show here after they finish." | "您新增到我的行程的行程完成後將顯示於此。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try a different station name." | "請嘗試其他車站名稱。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try a terminal or nearby street name." | "請嘗試總站或附近街道名稱。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try again" | "重試" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try Again" | "重試" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try All to include other service types, or choose a different date." | "嘗試「全部」以包含其他服務類型，或選擇其他日期。" | Empty state subtitle suggesting switching filter to All or choosing another date |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try another day or check back closer to service hours." | "請嘗試其他日期，或在接近服務時段時再查看。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try another destination or check again later." | "請嘗試其他目的地或稍後再試。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try another destination or choose a different date." | "嘗試其他目的地或選擇其他日期。" | Empty state subtitle suggesting another destination or date |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try another destination or pull to refresh." | "請嘗試其他目的地或下拉重新整理。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try another line or remove the filter." | "請嘗試其他路線或移除篩選。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Try searching for something else or suggest this feature." | "請嘗試搜尋其他內容，或建議此功能。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Turn off Direct trips only to see trips with a transfer." | "關閉「僅直達行程」以查看需轉乘的行程。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Turn on notifications" | "開啟通知" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Under Review" | "審核中" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Union Station Bus Terminal · Bay Street" | "Union Station Bus Terminal · Bay Street" | Note shown on Union Station buses tab. Keep 'Union Station Bus Terminal · Bay Street' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Union Station concourse" | "Union Station 大堂" | Reference transit map title: Union Station concourse. Keep 'Union Station' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Union Station lower level" | "Union Station 下層" | Reference transit map title: Union Station lower level. Keep 'Union Station' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Unknown station %@." | "未知車站 %@。" | Siri response when a station is not recognized. Do not translate the station code. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Unknown station code %@." | "未知車站代碼 %@。" | Siri response when a station code is not recognized. Do not translate the station code. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Unlock lifetime" | "解鎖終身版" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Unlock lifetime for %@" | "以 %@ 解鎖終身版" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Unread" | "未讀" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Untrack train" | "取消追蹤列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "UP Direction" | "UP 方向" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Up to %lld more" | "最多還有 %lld 個" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "UPCOMING" | "即將" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "UPCOMING BUSES" | "即將到站巴士" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "UPCOMING TRAINS" | "即將到站列車" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Updated %@" | "已更新 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Upvote. Current count: %lld" | "點讚。目前數量：%lld" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "View all" | "查看全部" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "View station performance and stats" | "查看車站表現和統計" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "View tracked" | "查看已追蹤" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Visit gotransit.com" | "造訪 gotransit.com" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Waiting room" | "候車室" | Station facility chip: waiting room |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Walk to %@" | "步行至 %@" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Walk to %@. It leaves at %@." | "步行至 %@。%@ 出發。" | Notification body telling the rider to walk to the boarding stop with a departure time. Do not translate the stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Walk to %@. It leaves soon." | "步行至 %@。即將出發。" | Notification body telling the rider to walk to the boarding stop, departure time unknown. Do not translate the stop name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Washrooms" | "洗手間" | Station amenity chip: washrooms |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Weekdays" | "平日" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Weekends" | "週末" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Welcome to %@!" | "歡迎使用 %@！" | Arrival notification title. Do not translate the station name. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Welcome to %@! %@" | "歡迎使用 %@！%@" | Arrival notification title with a weather badge. Do not translate the station name or the weather badge. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Welcome to %@!%@" | "歡迎使用 %@！%@" | Debug arrival notification title. Do not translate the station name or the weather badge. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Westbound" | "西行" | Cardinal direction: Westbound |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "What’s new in" | "新功能" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Where's My Bus?" | "我的巴士在哪？" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Where's My Train?" | "我的列車在哪裡？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Whole %@ line" | "整條 %@ 線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Why is this feature helpful? What problem does it solve?" | "此功能為何有用？它解決了什麼問題？" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Widget is wrong or not updating" | "小工具資訊有誤或未更新" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Winter" | "冬季" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Wrapped" | "年度回顧" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Wrapped %@" | "%@ 年度回顧" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Year" | "年" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Yes" | "是" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "You rode for " | "您搭乘了 " | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "You're at Union. Open Trips to price a journey." | "您在 Union。開啟行程以估算票價。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "You’re currently offline" | "您目前處於離線狀態" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "You’re currently offline. Connect to the internet to track trains." | "您目前處於離線狀態。請連接網路以追蹤列車。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "You've sent a lot of reports. Try again in a little while." | "您已傳送較多回報，請稍後再試。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your %@ recap is waiting" | "您的 %@ 回顧已就緒" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "your bus" | "您的巴士" | Fallback name for a bus route when the route code is unknown |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your choices are saved on this device. Live Activity alert settings could not sync yet." | "您的選擇已儲存在此裝置上。即時動態提醒設定尚未同步。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your report includes this trip's details, the app's diagnostics log and any screenshots you add so we can trace what went wrong. It doesn't include your name or email, and photo location and camera details are removed." | "您的報告包含本次行程的詳細資訊、應用程式的診斷記錄以及您新增的任何截圖，以便我們追查問題所在。它不包含您的姓名或電子郵件，照片的位置和相機資訊也會被移除。" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "YOUR ROUTE" | "您的路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your screenshots couldn't be sent. Remove some or send the report without them." | "無法傳送截圖，請移除部分截圖或直接傳送回報。" | UI label or message localized for Ontario languages. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your stations & lines" | "您的車站和路線" |  |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "your stop" | "您的車站" | Fallback name for the stop where a rider should get off |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your stop is coming up next." | "下一站就是您的下車站。" | Scheduled approaching-destination body for a train trip |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your stop won’t be served" | "將不停靠您的車站" | Notification title when the rider's boarding stop is being skipped |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "your train" | "您的列車" | Fallback name for a train route when the line name is unknown |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your trip is scheduled to arrive in about 5 minutes." | "您的行程預計約 5 分鐘後抵達。" | Scheduled approaching-destination body for a bus trip |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Your trip is scheduled to arrive now. Remember to tap off your PRESTO or card!" | "您的行程預計現在抵達。別忘了刷出您的 PRESTO 卡！" | Scheduled arrival notification body. Keep 'PRESTO' untranslated. |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Estimated" | "預計" | Live Activity arrival status when the feed is stale |
| [ ] | `Go Transit-Tracker/Resources/Localizable.xcstrings` | "Last estimate" | "最後預計" | Live Activity arrival status when past ETA without destination arrival |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | " at %@" | " %@" | Time suffix appended to a vehicle label, e.g. ' at 4:57 PM' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@ · Delayed" | "%@ · 延誤" | Live Activity subtext with a delayed suffix appended |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@ %@, scheduled journey" | "%@ %@，計畫行程" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@ to %@" | "%@ 到 %@" | Dynamic Island status showing distance to the boarding station, e.g. '8.5 km to Union'. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@ to %@, %lld percent of approach" | "%@ 至 %@，接近度 %lld%%" | Accessibility label describing distance to the boarding station and approach progress. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@ train" | "%@ 次列車" | Live Activity vehicle label for a train, e.g. 'Lakeshore West train'. Do not translate the line name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@, %@, %@ to %@, departs at %@%@" | "%@、%@、%@ 至 %@，%@%@ 出發" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@, %lld percent of approach" | "%@，接近度 %lld%%" | Accessibility label describing the train's approach phrase and approach progress |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%@%@ to %@" | "%@%@ 至 %@" | Live Activity boarding subtitle: optional platform prefix, vehicle, and destination. Do not translate station, platform, or vehicle names. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld hr" | "%lld 小時" | Ride duration in whole hours, e.g. '2 hr' Short duration in whole hours, e.g. '2 hr' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld hr %lld min" | "%lld 小時 %lld 分鐘" | Short duration in hours and minutes, e.g. '1 hr 20 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld hr %lld mins" | "%lld 小時 %lld 分鐘" | Ride duration in hours and minutes, e.g. '1 hr 20 mins' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld min" | "%lld 分鐘" | Short duration in minutes, e.g. '5 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld mins" | "%lld 分鐘" | Ride duration in minutes, e.g. '45 mins' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld more stops" | "還有 %lld 站" | Live Activity headline with number of remaining stops, e.g. '3 more stops' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld stops" | "%lld 站" | Count of remaining stops on a leg, e.g. '3 stops' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld stops from %@" | "距 %2$@ 還有 %1$lld 站" | Live Activity approach display: N stops from the boarding station. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld stops left" | "還剩 %lld 站" | Live Activity secondary text with number of stops remaining, e.g. '3 stops left' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "1 hour" | "1 小時" | Label for a reminder lead time of one hour. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "1 month free" | "免費 1 個月" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "1 stop from %@" | "距 %@ 還有 1 站" | Live Activity approach display: one stop from the boarding station. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "5 minutes" | "5 分鐘" | Label for a reminder lead time of 5 minutes. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "10 minutes" | "10 分鐘" | Label for a reminder lead time of 10 minutes. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "12-hour" | "12 小時制" | Name of the time format preference. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "15 minutes" | "15 分鐘" | Label for a reminder lead time of 15 minutes. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "24-hour" | "24 小時制" | Time format preference: 24-hour. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "30 minutes" | "30 分鐘" | Label for a reminder lead time of 30 minutes. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "45 minutes" | "45 分鐘" | Label for a reminder lead time of 45 minutes. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "A route" | "一條路線" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Approaching %@, %lld percent of approach" | "正在接近 %@，接近度 %lld%%" | Accessibility label describing approach toward the boarding station. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrival platform %@" | "抵達月台 %@" | Accessibility label for the arrival platform. Do not translate the platform value. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrival platform %@, %@" | "抵達月台 %@，%@" | Accessibility label for the arrival platform and status. Do not translate the platform value. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrive · %@" | "抵達 · %@" | Live Activity secondary hint showing the arrival platform, e.g. 'Arrive · P5'. Do not translate the platform value. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrive at %@" | "抵達 %@" | Live Activity bottom row showing scheduled arrival time, e.g. 'Arrive at 4:57 PM' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrived" | "已抵達" | CarPlay next-stop countdown when arrived CarPlay next-stop countdown when arrived at the destination Dynamic Island status when the trip has arrived Live Activity banner primary text when the trip has arrived Live Activity banner secondary text when the trip has arrived Live Activity headline when the trip has arrived Live Activity small family center label when the trip has arrived |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrived · %@" | "已抵達 · %@" | Dynamic Island status: arrived, with an early/late detail appended |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrived at " | "已到達 " | Live Activity banner prefix before the current station name. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrived at %@" | "已抵達 %@" | Accessibility label when the trip has arrived. Do not translate the station name. Dynamic Island status when stopped at an intermediate station. Do not translate the station name. Live Activity arrival card headline when arrived. Do not translate the station name. Live Activity bottom row showing arrival time, e.g. 'Arrived at 4:57 PM' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrives at %@" | "於 %@ 抵達" | Accessibility label for the arrival time |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "ARRIVES IN" | "抵達倒數" | Live Activity small family center label above a countdown to arrival |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arrives in " | "距離到達 " | Live Activity banner prefix before a countdown timer, e.g. 'Arrives in 5 min'. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arriving" | "即將抵達" | CarPlay next-stop countdown when arriving Dynamic Island status while approaching the destination |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arriving at " | "即將到達 " | Live Activity banner prefix before the destination station name. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arriving at %@" | "正在抵達 %@" | Dynamic Island status while approaching the destination. Do not translate the station name. Live Activity arrival card headline when arriving. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arriving in " | "距離到達 " | Live Activity banner prefix before a countdown timer, e.g. 'Arriving in 5 min'. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Arriving shortly" | "即將抵達" | Live Activity banner primary text when arrival is imminent |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "At %@" | "在 %@" | Live Activity approach display when the inbound train is at a named station. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "At station" | "已在車站" | Live Activity approach display when the inbound train is at an unnamed station |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Board at %@" | "在 %@ 登車" | Live Activity headline telling the rider where to board. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Boarding" | "登車中" | CarPlay pre-departure status: boarding now Departure status: train is boarding now Widget departure status: boarding now |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "BOARDING" | "登車中" | Live Activity small family center label when the train is boarding |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Boarding at " | "正在登車：" | Live Activity banner prefix before the boarding station name. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Boarding at %@ · %@" | "在 %@ 登車 · %@" | Dynamic Island status while boarding at the origin, with a departure phrase. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Boarding stop" | "上車站" | Fallback name for the first stop of a leg when no stop name is known |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Bus %@" | "巴士 %@" | Accessibility label for a bus leg. Do not translate the route code. Live Activity vehicle label for a bus. Do not translate the route code. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Buses" | "巴士" | Contextual-menu label for the buses option in the Routes page. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Cancelled" | "已取消" | CarPlay pre-departure status: cancelled Departure status: trip is cancelled Widget departure status: cancelled |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "CANCELLED" | "已取消" | Live Activity small family center label when the trip is cancelled |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Change at %@" | "在 %@ 轉乘" | Live Activity headline telling the rider where to transfer. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Check Commute" | "查看通勤" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Commute" | "通勤" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Content" | "內容" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Dark" | "深色" | Name of the "dark" appearance mode. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Delayed" | "延誤" | CarPlay pre-departure status: delayed Departure status: train is behind schedule Widget departure status: delayed |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Delayed %@" | "延誤 %@" | Widget departure status with delay detail, e.g. 'Delayed +5 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departed" | "已發車" | Departure status: train has already left Live Activity countdown phrase when the train has departed Live Activity status when the train has left the origin Widget departure status: already left |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departs at %@" | "%@ 發車" | Accessibility label for the departure time |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "DEPARTS IN" | "發車倒數" | Live Activity small family center label above a countdown to departure |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departs in %@" | "%@ 後發車" | Boarding secondary line showing time until departure, e.g. 'Departs in 5 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departs now" | "即將發車" | Boarding secondary line when the train departs within two minutes Dynamic Island status when departure is imminent Live Activity banner primary text when departure is imminent |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departure in" | "出發倒數" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departure in " | "距離發車 " | Live Activity banner prefix before a countdown timer, e.g. 'Departure in 5 min'. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departure in %@" | "%@ 後出發" | Dynamic Island status showing time until departure, e.g. 'Departure in 5 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departure: %@" | "出發：%@" | Calendar note line showing the departure time |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Departures" | "出發" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Destination" | "目的地" | Fallback name for the last stop of a leg when no stop name is known Live Activity banner primary text fallback when the destination station name is unknown |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Early" | "提前" | Departure status: train is ahead of schedule Widget departure status: ahead of schedule |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Early %@" | "提前 %@" | Widget departure status with early detail, e.g. 'Early 2 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Early %lld min" | "提前 %lld 分鐘" | Departure status with early amount, e.g. 'Early 1 min' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Estimated from GO's latest times" | "根據 GO 最新時間估算" | Live Activity banner secondary text when estimating from schedule. Keep 'GO' untranslated. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Estimated from last update at %@" | "根據 %@ 的最後更新估算" | Live Activity banner secondary text noting the last live update time |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "From" | "出發" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "GO RIDER" | "GO 乘客" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "GO Station" | "GO 車站" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "in " | "剩餘 " | UI label or message localized for Ontario languages. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train %@" | "到站列車 %@" | Live Activity subtext describing the inbound train's approach, e.g. 'Inbound train at Malton'. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train at %@" | "到站列車於 %@" | Live Activity subtext showing where the inbound train currently is. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train delayed" | "到站列車延誤" | Live Activity subtext when the inbound train is delayed |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train delayed %@" | "到站列車延誤 %@" | Live Activity subtext showing the inbound train is delayed with a detail value |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train en route from %@" | "到站列車正從 %@ 駛來" | Live Activity subtext showing where the inbound train departed from. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train is %@ away" | "到站列車還有 %@" | Live Activity subtext showing the inbound train's distance, e.g. 'Inbound train is 8.5 km away' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Inbound train on schedule" | "到站列車準點" | Live Activity subtext when the inbound train is on schedule |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Late" | "誤點" | Compact widget departure status shown in the small widget when delayed |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "LEAVE IN" | "出發倒數" | Live Activity small family center label above a countdown to when the rider should leave |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Leaves in " | "距離發車 " | UI label or message localized for Ontario languages. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Light" | "淺色" | Name of the "Light" appearance mode. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Likely departed" | "可能已發車" | Dynamic Island status when the train has probably departed Live Activity banner primary text when the train has probably departed but GO hasn't confirmed |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Line: %@" | "路線：%@" | Calendar note line showing the GO line name. Do not translate the line name itself. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Live departures and platforms on your Home Screen." | "在主畫面上顯示即時出發和月台。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Live tracking unavailable" | "即時追蹤無法使用" | Departure status: real-time tracking data is not available Dynamic Island status when real-time tracking is unavailable Live Activity subtext when real-time tracking is unavailable |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "My saved trips" | "我儲存的行程" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "My Trips" | "我的行程" | Widget header title when no trips are configured |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Next departure times for your corridor with platform and status. Requires Pro." | "顯示您所在走廊的下次出發時間、月台和狀態。需要 Pro。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Next stop" | "下一站" | CarPlay label when the next stop name is unknown |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Next stop " | "下一站 " | Live Activity banner prefix before the next station name. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Next stop %@" | "下一站 %@" | CarPlay label naming the next stop, e.g. 'Next stop Exhibition'. Do not translate the station name. Dynamic Island status showing the next stop. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Next Stop %@" | "下一站 %@" | Dynamic Island status showing the next stop. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "No trips added" | "未新增行程" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "No upcoming departures" | "沒有即將出發的班次" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Now" | "現在" | Live Activity countdown value when the event is happening now |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "On the way" | "途中" | Dynamic Island status fallback while en route |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "On time" | "準點" | Widget departure status: on schedule |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "On Time" | "準點" | CarPlay pre-departure status: on time Departure status: train is running on schedule |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Open Commute" | "開啟通勤" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Opens the app to your commute departures." | "開啟應用程式並顯示您的通勤出發班次。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Platform --" | "月台 --" | Live Activity placeholder for an unknown platform Widget placeholder for an unknown platform |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Platform %@" | "月台 %@" | Accessibility label for a known platform. Do not translate the platform value. Accessibility label for a platform. Do not translate the platform value. Live Activity platform label, e.g. 'Platform 5'. Do not translate the platform value. Widget platform label, e.g. 'Platform 5' or 'Platform 5 \| 6'. Do not translate the platform numbers. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Platform %@ · " | "%@ 月台 · " | Live Activity platform prefix for the boarding subtitle. Do not translate the platform value. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Platform unknown" | "月台未知" | Accessibility label when the platform is unknown |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Quickly open the app to your commute departures." | "快速開啟應用程式並顯示您的通勤出發班次。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Requires GO transit watch Pro to show a live departure on your Lock Screen." | "需要 GO transit watch Pro 才能在鎖定畫面上顯示即時出發。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Ride · %@" | "乘坐 · %@" | Live Activity footer ride summary, e.g. 'Ride · 45 mins' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Ride to %@" | "乘車前往 %@" | Live Activity headline while riding toward the destination. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Routes" | "路線" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Running late" | "正在誤點" | Live Activity banner primary text when the inbound train is behind schedule |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled" | "按計劃" | CarPlay pre-departure status: scheduled Departure status shown under a clock time when live tracking is unavailable Widget departure status: scheduled, live tracking unavailable |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "SCHEDULED" | "按計劃" | Live Activity small family center label when only scheduled times are available |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled arrival in " | "預計到達剩餘 " | Live Activity banner prefix before a countdown timer, e.g. 'Scheduled arrival in 5 min'. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled journey progress" | "計畫行程進度" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled times" | "計畫時間" | Live Activity subtext when only scheduled (non-live) times are available Live Activity subtitle when only scheduled (non-live) times are available |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled times, no live data from GO" | "計畫時間，無來自 GO 的即時資料" | Live Activity banner secondary text when only scheduled times are known. Keep 'GO' untranslated. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Scheduled to depart at %@, live update unavailable" | "計畫於 %@ 出發，即時更新無法使用" | Accessibility label for the departure time when the live update is unavailable |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "shortly" | "即將" | Countdown fallback when the departure is imminent, e.g. 'Departs in shortly' |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show" | "顯示" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show ${contentType}" | "顯示 ${contentType}" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show ${contentType} from ${fromStation} to ${toStation}" | "顯示從 ${fromStation} 到 ${toStation} 的 ${contentType}" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show ${fromStation} to ${toStation}" | "顯示 ${fromStation} 到 ${toStation}" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show the next GO departures for a selected route." | "顯示所選路線的下幾班 GO 出發。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Show your saved trips, or the next departures for a route." | "顯示您儲存的行程，或某條路線的下幾班出發。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Status: %@" | "狀態：%@" | Calendar note line showing the trip status |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "System" | "跟隨系統" | Display name for the "System" appearance mode. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Tap to plan a trip" | "點按以規劃行程" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Time remaining to %@: %@" | "到 %@ 的剩餘時間：%@" | Accessibility label for the countdown to the destination. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Time remaining to %@: %@, based on last live update" | "到 %@ 的剩餘時間：%@，基於最後一次即時更新" | Accessibility label for the countdown, with a note that it is based on the last live update. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "To" | "抵達" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "TRACKING" | "追蹤中" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Train %@" | "%@ 次列車" | Accessibility label for a train leg. Do not translate the route code. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Train departed " | "列車已自以下站點發車：" | Live Activity banner prefix before the departed station name. Keep the trailing space. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Train departed %@" | "列車已發車 %@" | Dynamic Island status after the train left the origin. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Train has been cancelled" | "列車已取消" | Live Activity banner primary text when the train is cancelled |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Trains" | "列車" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Trains & buses" | "列車和巴士" | Contextual-menu label for the "both" route service mode (trains and buses). |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Trip %lld percent complete, %@ until %@" | "行程完成 %lld%%，距 %@ 還有 %@" | Accessibility label describing trip progress and time remaining to the destination. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Trip cancelled" | "行程已取消" | Live Activity headline when the trip is cancelled |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Trip: %@" | "行程：%@" | Calendar note line showing the trip number |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Unlock widgets" | "解鎖小工具" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "until %@" | "距 %@" | Live Activity subtitle, e.g. 'until Union Station'. Do not translate the station name. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "UPCOMING" | "即將" | Section header for the upcoming list in the upcoming view. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "UPCOMING BUSES" | "即將到站巴士" | Section header for the upcoming list of buses. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "UPCOMING TRAINS" | "即將到站列車" | Section header for the upcoming trains list in the upcoming departures view. |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Updated %@" | "已更新 %@" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Your saved trips or a route, with simple times, platform, and status. Requires Pro." | "您儲存的行程或某條路線，包含簡單時間、月台和狀態。需要 Pro。" |  |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Estimated" | "預計" | Live Activity arrival status when the feed is stale |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "Last estimate" | "最後預計" | Live Activity arrival status when past ETA without destination arrival |
| [ ] | `GoTransitTrackerWidgets/Localizable.xcstrings` | "%lld min late" | "延誤 %lld 分鐘" | Suffix showing how many minutes late a trip is, e.g. '9 min late' |
| [ ] | `Go Transit-Tracker/Resources/InfoPlist.xcstrings` | "NSCalendarsWriteOnlyAccessUsageDescription" | "GO transit watch 會將您儲存的班次加入行事曆，讓您準時前往車站。" | Permission prompt shown when saving a departure to the calendar. |
| [ ] | `Go Transit-Tracker/Resources/InfoPlist.xcstrings` | "NSLocationWhenInUseUsageDescription" | "GO transit watch 會使用您的位置來建議附近的車站，並可自動選取您的出發車站。" | Permission prompt shown when requesting location for nearby stations. |
| [ ] | `Go Transit-Tracker/Resources/InfoPlist.xcstrings` | "NSUserTrackingUsageDescription" | "您的資料將用於向您顯示更相關的廣告。您可以隨時在「設定」中變更此選項。" | App Tracking Transparency prompt shown for personalized ads. |
