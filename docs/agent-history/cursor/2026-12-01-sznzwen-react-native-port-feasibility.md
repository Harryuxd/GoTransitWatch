---
provider: cursor
id: 58c51b99-8d2b-4144-8ecb-cb73fc48d4fe
handle: sznzwen
title: "React Native port feasibility"
branch: 
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-12-01T00:52:00.000Z
updated: 2026-12-01T00:53:28.499Z
messages: 14
---
# React Native port feasibility (cursor sznzwen)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-12-01T00:52:00.000Z
updated: 2026-12-01T00:53:28.499Z

#0 user 2026-12-01 00:52
how easy is it to port to react native, i already did a port to android using skip but not sure if i should do react native but the live ativity stuff might be hard and also also things

#1 assistant
I’ll start from the project memory so the port answer matches how the app is actually built, then look at the iOS-only pieces that would be hardest in React Native.

#2 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#3 assistant
The app is a large SwiftUI product with Live Activities, widgets, Watch, and CarPlay. Next I’ll check how far the Skip Android port already went, because that is the real baseline for a React Native port.

#4 -> grep Skip|skipstone|android in /Users/harryoluarry/Go Transit-Tracker

#5 -> glob **/*Skip* in /Users/harryoluarry/Go Transit-Tracker

#6 -> grep Skip|Android|React Native|react-native in /Users/harryoluarry/Go Transit-Tracker/memory.md

#7 -> glob **/*.{kt,kts} in /Users/harryoluarry/Go Transit-Tracker

#8 -> grep skip.yml|SkipUI|android-waitlist in /Users/harryoluarry/Go Transit-Tracker

#9 -> glob **/*LiveActivity* in /Users/harryoluarry/Go Transit-Tracker

#10 -> $ echo "swift files:" && find . -name '*.swift' -not -path './docs/*' -not -path './.git/*' | wc -l && echo "swift lines:" && find . -name '*.swift' -not -path './docs/*' -not -path './.git/*' -print0 | xargs -0 wc -l | tail -1 && echo "--- by top dir ---" && find . -name '*.swift' -not -path './docs/*' -not -path './.git/*' | awk -F/ '{print $2}' | sort | uniq -c | sort -nr | head -20 && echo "-…

#11 -> grep CarPlay|ActivityKit|WidgetKit|AppIntent|StoreKit|WatchConnectivity in /Users/harryoluarry/Go Transit-Tracker

#12 -> glob **/*Watch* in /Users/harryoluarry/Go Transit-Tracker

#13 assistant
A React Native port is a rewrite, and Live Activities are the easy part of why it is a bad trade. The app in this repo is about 330 Swift files and 98,000 lines. The Lock Screen and Dynamic Island UI alone is about 6,000 lines in `GoTransitTrackerWidgets/TripReminderLiveActivity.swift`. Skip was the cheaper Android path because it kept that Swift. React Native throws the UI away and still leaves the Apple-only surfaces in Swift.

## Live Activities

React Native cannot render a Live Activity. Libraries such as `expo-live-activity` only send a content-state payload from JavaScript into a WidgetKit extension you still write in SwiftUI. Dynamic Island, the Lock Screen card, the CarPlay and Watch small layout, and the ActivityKit push token all stay native.

Your push server already speaks that ActivityKit payload (board-by time, stop spine, cancelled trips, stale glance positions). A React Native app would call the same server and still need the Swift widget. Android has no equivalent. The Skip port already did the right Android stand-in: an ongoing notification (`LiveUpdateNotifier`), not a Live Activity. React Native does not improve that.

## The rest that stays native

These do not move into React components:

- Home Screen widgets
- CarPlay and the Watch app
- StoreKit, promo codes, and the grace-period entitlement rules
- Siri and App Intents
- Alternate app icons, App Groups shared with the widget, and the notification service extension
- The V2 shell: a native map with a sheet that has detents, stacked trip sheets, and the spotlight tour anchored in UIKit

Maps, haptics, and AdMob can be bridged. They will not match the current sheet, glass, and haptic behavior without a lot of native code around them.

## What would actually port

The Metrolinx clients, station catalog, boards, search, and settings screens are ordinary UI plus JSON. The on-device RAPTOR planner, GTFS parsing, and the 12-second source budget are portable logic, but you would reimplement them in TypeScript and re-fight the same main-thread problems you already fixed in Swift. The Vercel server stays as it is.

## Compared with Skip

Skip meant one Swift codebase and a second UI that drifted. The changelog shows repeated “fix it on iOS and on Skip” edits. React Native is a third client. Every board-by, cancellation, and alert-label change would land in Swift, in the server, and again in JavaScript. The Skip sources are not in this repo anymore, so a React Native app would not inherit that port.

Keep Android on Skip or a thin Kotlin app: schedules, alerts, and an ongoing notification. Leave Live Activities, widgets, CarPlay, and Watch on iOS. A React Native rewrite only pays off if you are willing to ship a simpler Android product and maintain it separately from the App Store app.
