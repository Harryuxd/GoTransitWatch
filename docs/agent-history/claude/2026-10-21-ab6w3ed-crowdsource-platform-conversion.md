---
provider: claude
id: ac5dd756-6151-41b8-ba55-38e1d88a2fb8
handle: ab6w3ed
title: "Crowdsource platform conversion"
branch: release/testflight-1.0
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-10-21T23:47:07.388Z
updated: 2026-10-21T23:47:38.288Z
messages: 6
---
# Crowdsource platform conversion (claude ab6w3ed)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-10-21T23:47:07.388Z
updated: 2026-10-21T23:47:38.288Z

#0 user 2026-10-21 23:47
can we turn our app to a crowd source platform?
How?

#1 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && ls && ls Docs 2>/dev/null | head -50 && git ls-files | grep -v node_modules | sed 's|/[^/]*$||' | sort | uniq -c | sort -rn | head -30

#2 <- Config Go Transit-Tracker Go Transit-Tracker-Info.plist Go Transit-Tracker.xcodeproj Go Transit-TrackerTests Go Transit-TrackerUITests GoTransitNotificationService GoTransitTracker.storekit GoTransitTrackerWidgets docs fastlane firestore.ru … 90524d 8 Go Transit-TrackerUITests 7 live-activity-server 7 docs/research/flighty-com-bb03749e/android-waitlist-6d977009 7 Go Transit-Tracker/Services 6 site/ui

#3 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && cat firestore.rules | head -60; ls functions live-activity-server/lib Go\ Transit-Tracker/Services; grep -ril "crowd\|report\|occupancy\|crowding" --include=*.swift "Go Transit-Tracker" | head; head -60 docs/market-research-2026-04-07.md

#4 <- rules_version = '2'; service cloud.firestore { match /databases/{database}/documents { // Feature Requests collection match /feature_requests/{requestId} { // Anyone using the app (authenticated anonymously or with an account) can read feat … just a design preference. ### 2. Platform visibility is one of the highest-value features Platform information keeps appearing across: - GoTrack app positioning

#5 assistant 2026-10-21 23:47
Yes, but I'd add crowdsourcing as a layer on top of the official GO data rather than turn the whole app into a crowdsourced platform. Riders will always trust Metrolinx's feed for schedules, platforms and delays. What crowdsourcing can add is the information the official feed doesn't have, and that's the part that would set the app apart. Transit (the app) already does this with its "GO" crowd reports, so this is a proven idea, not a gamble.

## What riders could report that GO doesn't publish

These are ranked by how useful I think they'd be compared with how hard they are to build:

1. **Crowding per train or car:** "Car 4 has seats" or "standing room only." GO publishes nothing on this, and it's the main thing riders ask about.
2. **What's happening on board when the feed is vague:** "Stopped outside Exhibition, police activity," "Doors not opening in car 6." Reports like these often come in 5 to 15 minutes before an official alert.
3. **Station conditions:** broken elevator or escalator, a closed Presto machine, a packed parking lot. Parking fill level is a big deal for commuters on the Lakeshore lines.
4. **Platform confirmation at Union:** "Boarding now on 11," for the gap before GO posts the platform.
5. **Which car is quietest or best placed for the exit.** This fits naturally with the Union transfers update you already have planned.

## How it fits what you've already built

You have most of the plumbing already:

- **Firebase anonymous auth and Firestore:** `firestore.rules` already has a create-and-vote pattern for `feature_requests`. A `reports` collection would follow the same structure, keyed by trip ID, station and time, with a short time-to-live (reports should expire after about 30 to 60 minutes).
- **`live-activity-server`:** it already polls GO, tracks trips in `session-store.ts` and sends pushes through `apns.ts`. It could combine crowd reports into a per-trip signal ("3 riders report crowding") and push it into the Live Activity and favourite alerts, so reports actually reach people instead of sitting on a screen nobody opens.
- **Live Activity and trip view:** add one-tap reporting ("Seats? Lots / Some / None") on the trip someone is already tracking. That's the lowest-friction place to ask.

## What decides whether it works

- **Volume:** you need enough reports per train. Start with a single question (crowding) on tracked trips only, where there's a captive audience every day. Don't launch ten report types to an empty room.
- **Trust:** show how many people reported and how recently ("2 reports, 4 min ago"). Weight each report by whether the person is actually on that train, which location plus their tracked trip can confirm. Let others confirm or dispute a report, and down-weight users whose reports keep getting disputed.
- **Abuse:** use App Check, rate limits in Firestore rules or Cloud Functions, and only preset choices, with no free text at first. Free text needs moderation and creates App Store guideline 1.2 obligations for user-generated content (report and block tools, a moderation policy).
- **Privacy:** reports must not be linked to a person's location history. Update the privacy nutrition labels and your privacy page.
- **Rewards:** a bit of thanks goes a long way, for example "You helped 140 riders this week." Gamifying it with points and leaderboards tends to bring in junk reports.

## Suggested order

1. Ship 1.0 as it is now. Don't add this to the TestFlight release branch.
2. Union transfers (already planned as the first post-1.0 update).
3. **Crowding reports on tracked trips:** one question, preset answers, aggregated on the server and shown in the trip view and Live Activity.
4. Then station issues and parking, once you can see that people really do submit reports.

If you'd like, I can write up a short design doc for step 3 covering the Firestore schema, rules, how the server combines reports and the UI touchpoints, so it's ready once 1.0 is out.
