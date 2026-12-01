---
provider: cursor
id: 900129ea-4dbd-4f29-ae64-23bd4f7ea909
handle: 74cbjc8
title: "AI use cases in app"
branch: 
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-12-01T03:06:00.000Z
updated: 2026-12-01T03:07:32.459Z
messages: 12
---
# AI use cases in app (cursor 74cbjc8)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-12-01T03:06:00.000Z
updated: 2026-12-01T03:07:32.459Z

#0 user 2026-12-01 03:06
any use case for ai in our app? /openspec-explore

#1 assistant
I'll look at what the app already does and any OpenSpec work in flight, then think through where AI would actually help a GO rider.

#2 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#3 -> $ openspec list --json; echo "---SPECS---"; openspec list --specs --json

#4 assistant
Ask GO was already removed. I'll pull why, and what's left of Siri and the planner, so the use-case question sits on that history.

#5 -> grep Ask GO|FoundationModels|assistant in /Users/harryoluarry/Go Transit-Tracker

#6 -> grep Ask GO|removed.*assistant|Foundation Models|Gemini in /Users/harryoluarry/Go Transit-Tracker/docs/agent-history

#7 -> read /Users/harryoluarry/Go Transit-Tracker/openspec/config.yaml

#8 -> grep Removed the Ask GO|why.*Ask GO|Ask GO was in /Users/harryoluarry/Go Transit-Tracker/memory.md

#9 -> grep Ask GO|ask go|FoundationModels in /Users/harryoluarry/Go Transit-Tracker/docs

#10 -> grep GOAssistantIntents|struct.*Intent in /Users/harryoluarry/Go Transit-Tracker

#11 assistant
There is a use case, and it is a narrow one. A chat assistant is the shape you already tried and removed.

Ask GO shipped as on-device Apple Foundation Models plus a Gemini fallback, then came out on 22 September 2026. The sheet, quota, cloud client, Control Center button, and paywall source all went with it. The Vercel `/api/assistant` route was deleted on 23 November so a dead Gemini key could not keep spending. What stayed is the useful part: Siri and Shortcuts that call real tools and return cards — next trains, platforms, line alerts, nearest station, amenities, commute.

That split is the whole lesson.

```
RIDER QUESTION
      |
      v
+------------------+     +----------------------+
| Chat that writes |     | Slot fill, then a    |
| an answer        |     | tool you already own |
+------------------+     +----------------------+
      |                          |
      v                          v
 wrong platform,            RAPTOR, live feed,
 invented time,             alerts, platforms
 "about 8"                  |
                            v
                       one sentence
                       built from those facts
```

GO riders are asking for a time, a platform, a cancellation, or a connection. Those answers are already in the live feed, the on-device planner, and the alert index. A model that is allowed to compose the time will eventually name a train that is not running. Trip 3860 is the same class of failure: a confident number that is slightly wrong is how someone misses the train.

## Where a model still earns a place

**1. "Does this affect my train?"** This is the strongest in-app case. Favourite alerts already get a scope label (`[Danforth]`, `[Lakeshore East]`, `[Route 41 +1]`), and that label is deterministic. What the label cannot do is read a messy GO body — elevator, bus bridge, partial closure — and say whether it hits this rider's next departure and platform. The model should only see a fact pack: the alert text, the rider's next trip, the platform, and whether that trip is cancelled. The sentence is generated. The time, platform, and cancellation are not.

**2. A messy sentence into Search.** "I have to be at Union before 9" or "bus from Square One to Clarkson" is a parser in front of RAPTOR and the stop catalog, not a planner. Siri already covers the clean versions (`NextGOTrainsIntent`, `FindTrainPlatformIntent`, `NearestGOStationIntent`). The gap is free-form and mixed-language phrasing. If the parse is unsure, open the Search fields filled in. Do not answer in prose.

**3. GO alert bodies in the rider's language.** Chrome is localized (`en`, `fr-CA`, `zh-Hans`, `zh-Hant`, `pa`, `es-MX`, `hi`). Alert text from Metrolinx is not. Apple's Translation framework fits this better than a chat model: the source sentence stays visible, and a bad translation cannot change the departure.

## What looks like AI and is a join

| Job | Better tool |
|---|---|
| Next train, platform, fare, connection | Live feed, RAPTOR, fare API |
| "Usually late on Mondays" | Your own trip history, once `data.gotrain.cc` is not 403 |
| "Near the Rogers Centre" | MapKit place search. Walking legs are already deferred for lack of a router |
| Which line to favourite | They already pick lines in onboarding |
| Another Ask GO sheet | You deleted it for a reason |

A cloud model also fights the current server. Hobby is capped at 12 functions and you are at 11. An assistant route would be a twelfth function plus a key, latency on a platform, and answers you cannot stand behind. On-device avoids the key, and it only exists on phones that have Apple Intelligence, in languages that model actually speaks. A lot of this audience is on older iPhones, or reading Punjabi, Hindi, or Chinese UI.

## If it ever comes back

Keep it off the tab bar. No conversation history, no "ask me anything," no Pro cloud quota. One shot, tools only, and the UI is still a trip row or an alert row. The model writes the caption.

The job worth talking about next is the alert one: a rider following several stations gets a closure and cannot tell if their train is the one that changed. Is that the pain you are seeing, or is it something else — planning in a sentence, or alert text that stays English?
