---
provider: cursor
id: b498ce2c-8986-4255-a82e-683f575a255b
handle: 712cm1k
title: "post hog said This recording can't be played"
branch: 
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-11-10T18:19:00.000Z
updated: 2026-11-10T18:23:12.501Z
messages: 55
---
# post hog said This recording can't be played (cursor 712cm1k)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-11-10T18:19:00.000Z
updated: 2026-11-10T18:23:12.501Z

#0 user 2026-11-10 18:19
post hog said This recording can't be played
The snapshot of the screen taken when this recording started never reached PostHog, so there is nothing to play back. This usually happens when the browser is closed or goes offline before the recording finishes uploading.https://posthog.com/docs/session-replay/troubleshooting

#1 assistant
I'll check project memory and the PostHog setup on the site to see why the initial snapshot isn't uploading.

I need to read memory.md first, then check the PostHog setup, which is probably under site/web.

#2 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#3 -> grep posthog

#4 assistant
PostHog lives in the iOS app, not the website. Let me look at the analytics setup.

I've got it narrowed to the iOS app, which uses the PostHog iOS SDK. Next I'll read the memory section and the AppAnalytics code.

#5 -> read /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Services/AppAnalytics.swift

#6 -> grep (?i)posthog|session replay|replay in /Users/harryoluarry/Go Transit-Tracker/memory.md

#7 -> grep (?i)posthog in /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

#8 assistant
I'm looking at why the full iOS replay snapshot is missing. The likely suspects are wireframe mode, which doesn't play well with SwiftUI, and the timing of the first snapshot relative to when a window exists. I also want to check the batching: snapshots flush by count or interval, so a quick background or kill could leave the full snapshot unsent.

I'm also wondering whether the SDK needs `sessionReplayConfig` and the "session recording enabled" flag in the project settings, though recordings are clearly arriving, so some data gets through. I'll check where `LaunchColdStart.swift` calls configure relative to when a window exists.

#9 -> grep (?i)posthog|AppAnalytics\.configure in /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker

#10 assistant
I'm checking how the iOS SDK decides when to send the full snapshot: it goes out once per screen or window change, after remote config loads and recording is enabled, and events then get batch-flushed at flushAt.

I'm looking at whether the SDK flushes queued events when the app goes to background, since lifecycle events are turned off, and I'll check the source to confirm.

#11 -> $ d=$(ls -d ~/Library/Developer/Xcode/DerivedData/*/SourcePackages/checkouts/posthog-ios 2>/dev/null | head -1); echo $d; cd "$d/PostHog" && rg -n "didEnterBackground|willResignActive|isFullSnapshot|fullSnapshot|sentFullSnapshot|sessionReplayEnabled|isSessionReplayFlagActive|func flush\(" --type swift | head -60

#12 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && sed -n 350,375p PostHogSDK.swift && rg -n "sentFullSnapshot" -C3 Replay/*.swift | head -60 && sed -n 540,600p Replay/PostHogReplayIntegration.swift && rg -n "flushAt|flushIntervalSeconds|sessionReplayConfig|captureLogs|throttleDelay" PostHogConfig.swift Replay…

#13 assistant
The SDK holds snapshots in a buffer until remote config resolves and the minimum duration is met, so I need to find where the full snapshot gets built and how that buffer gets handled. I'll also check whether the minimum duration setting in project config can cause the buffer to be dropped, and look at the migrate path that handles buffering.

#14 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && sed -n 600,680p Replay/PostHogReplayIntegration.swift; rg -n "sentFullSnapshot|minimumDuration|func flush|replayQueue|flushAt" Replay/PostHogReplayIntegration.swift Replay/PostHogReplayQueue.swift | head -60

#15 assistant
The SDK looks solid, so the cause is probably on the session side. A single recording could fail if the session was too short, or if the app was closed or suspended before upload, or if the first frame was in the background and the full snapshot never got captured. There's also a known iOS case where the session ID rotates after inactivity or a background return, and I'm checking whether the new session would be missing its full snapshot.

I'm asking whether this is a widespread problem or just this one recording. It's probably benign for a one-off, so I'll check what the user can see in the recording's events. I can't reach PostHog directly, so I'm looking at the replay queue's flush triggers and whether lowering flushAt would help.

#16 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && sed -n 1,120p Replay/PostHogReplayQueue.swift; rg -n "sentFullSnapshot\s*=" -B8 Replay/ | head -50

#17 assistant
Most likely nothing is wrong with your setup. For a single recording, this message usually means the phone captured the start of the session but never uploaded it.

I checked the replay setup in `AppAnalytics.swift` and the PostHog iOS SDK you're on (3.92.0). Your config is fine: replay is on, it uses wireframe mode with masking, and setup runs shortly after launch. I didn't find anything in the app that would stop the first screen snapshot from being sent.

**How a recording ends up unplayable on iOS:**

- **The upload never happened.** Replay data is saved to the phone and sent in batches: when about 20 events pile up, every 30 seconds, or when the app goes to the background. If the rider was offline, or iOS suspended or killed the app before a batch went out, that data stays on the phone. It's only retried the next time they open the app. PostHog still lists the session because other events arrived, but the first snapshot is missing.
- **Some recordings may still upload.** If the rider opens the app again, the saved data can come through later. Recent sessions can fill in after a while.
- **Very short sessions are often affected.** A quick open-and-close, like checking a departure, doesn't leave much time for anything to upload.

**What I'd do:**

1. Check whether this is one recording or many. If it's an occasional short session, it's normal and you can ignore it. The [troubleshooting page](https://posthog.com/docs/session-replay/troubleshooting) linked in that message says the same.
2. If it's a large share of sessions, tell me. I'd turn on the SDK's debug logging in development builds, then reproduce it on a device to see whether the first snapshot is captured and when it gets sent.
3. In PostHog's replay settings, check the **minimum duration** and **sampling** values. They decide which sessions get kept, so they're worth knowing when you judge how many recordings are missing.

I haven't changed any code. I can't see your PostHog project from here, so I couldn't check how many recordings are affected.

I'm weighing whether unsent data really gets lost if the app closes, since events seem to be saved to disk and retried on the next launch. The remaining worry is the case where the user never reopens, or where a buffered snapshot was cleared because the session ended before the minimum duration.

I'm checking the app-specific angle now: the PostHog setup runs well after the splash screen, so that's not the issue. Another possibility is that the snapshot is still uploading and only goes out on the next app open. I'd suggest looking at how many recordings exist and their "$snapshot" events, and enabling debug logging if needed.

#18 user 2026-11-10 18:21
all the recordings dont work

#19 assistant
Since every recording fails, this is systemic rather than upload timing. I'll trace exactly when the SDK sends the first full snapshot.

I'm wondering if the failure is systemic, so I'm considering wireframe mode with SwiftUI, since the full snapshot is built from the view hierarchy and might fail on SwiftUI-heavy screens. I'll check the code that generates the full snapshot and the conditions under which it gets skipped, like whether it only goes out when the wireframe is non-nil or the meta event needs a window size.

Checking the full snapshot code path now.

#20 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && rg -n "sentFullSnapshot|sentMetaEvent|toRRWireframe|generateSnapshot|func captureScreenshot|func captureWireframe|screenshotMode|isSessionActive|getActiveWindow|keyWindow" Replay/PostHogReplayIntegration.swift | head -60

#21 assistant
Found it. Let me confirm the surrounding logic.

#22 -> read /Users/harryoluarry/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog/Replay/PostHogReplayIntegration.swift

#23 assistant
I've found the root cause: the app is SwiftUI, and with screenshotMode turned off, snapshot() returns every time, so no full snapshot ever gets captured and only touch events come through, which explains the broken recordings. Switching to screenshotMode = true should fix that, and in that mode maskAllTextInputs, maskAllImages, and maskAllSandboxedViews all apply, though plain text labels aren't masked by default, which I need to check against the privacy policy.

I'm still on the masking question: the privacy policy promises text and images are masked, so I need to check whether there's a `maskAllText` option in the config for screenshot mode.


The root view is SwiftUI, and wireframe mode bails on every frame, so no screen snapshot gets produced. I'm checking which masking options screenshot mode supports before I switch it on.

#24 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && rg -n "@objc public var" Replay/PostHogSessionReplayConfig.swift; rg -n "maskAllText\b|maskAllTextInputs" Replay/PostHogReplayIntegration.swift | head -20

#25 assistant
I'm checking what maskAllTextInputs actually covers for SwiftUI text in screenshot mode, starting around lines 990 to 1010 and then the SwiftUI handling.

#26 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && sed -n 930,1010p Replay/PostHogReplayIntegration.swift; sed -n 1355,1370p Replay/PostHogReplayIntegration.swift

#27 assistant
I'm noting that the masked text keeps privacy roughly intact, but the output is now a masked screenshot rather than a wireframe, so the privacy policy wording describing a wireframe will need updating in the app, the site, and the docs. I'm also starting to look at how map tiles from MapKit are handled.

I'm checking whether the map tiles from MapKit are covered by the masking, since the map might show the user's location dot. Maps don't render through SwiftUI Text, so I'll flag them as a possible leak and consider wrapping them with .postHogMask(), then confirm whether the app actually shows user location on any map.


The root cause is confirmed: with maskAllTextInputs, SwiftUI text and images stay masked in screenshot mode, so switching is safe. I'm checking whether any map shows the rider's location, since screenshots would capture those pixels.

#28 -> grep UserAnnotation|showsUserLocation|postHogMask|postHogNoCapture in /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker

#29 -> grep (?i)wireframe

#30 -> read /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Views/Shell/ShellMapLayer.swift

#31 assistant
The map has a user location dot and a recenter control, which would expose precise location in screenshot mode and go against our policy. I'll mask the whole map with `.postHogMask()` and check the exact modifier name in the SDK.


The shell map's rider dot would leak precise location in screenshot mode, against the privacy policy, so I'm masking the map too and checking the SDK's SwiftUI mask modifier name next.

#32 -> $ cd ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/posthog-ios/PostHog && rg -n "func postHogMask|func postHogNoMask" -A3 . | head; sed -n 420,432p "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Views/Shell/ShellMapLayer.swift" >/dev/null; rg -n "^import" "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Views/S…

#33 assistant
Now applying the fix: switch on screenshot mode, mask the map, and update the privacy copy that says "wireframe".

I'm checking whether any other maps display the user's location, and the grep turned up only the UserAnnotation, with no showsUserLocation on MKMapView. Next I'll update the config, the map, and the three privacy copy spots, then the memory.

#34 -> edit /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Services/AppAnalytics.swift

#35 -> edit /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Views/Shell/ShellMapLayer.swift

#36 -> edit /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Views/Shell/ShellMapLayer.swift

#37 -> edit /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Support/Core/LegalDocuments.swift

#38 -> edit /Users/harryoluarry/Go Transit-Tracker/site/web/legal/privacy/index.html

#39 -> edit /Users/harryoluarry/Go Transit-Tracker/docs/app-store/privacy-policy.md

#40 assistant
I can't confirm "low-resolution" is accurate, so I'll drop that word.

I'm questioning whether "low-resolution" is accurate, since I'm not sure what scale screenshot mode captures at, so I'll drop that word and just call it a capture of the app's screens.

#41 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && perl -pi -e "s/a low-resolution capture of the app/a capture of the app/g" "Go Transit-Tracker/Support/Core/LegalDocuments.swift" site/web/legal/privacy/index.html docs/app-store/privacy-policy.md && rg -n "capture of the app" "Go Transit-Tracker/Support/Core/LegalDocuments.swift" site/web/legal/privacy/index.html docs/app-store/privacy-policy.md |…

#42 assistant
Now a build to confirm it compiles, and a memory update.

#43 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild -scheme "Go Transit-Tracker" -destination 'generic/platform=iOS Simulator' -quiet build 2>&1 | grep -E "error:|BUILD" | head -20; echo "exit ${PIPESTATUS[0]}"

#44 -> grep ^\*\*Last updated|^## Recent change log in /Users/harryoluarry/Go Transit-Tracker/memory.md

#45 user 2026-11-10 18:22
nooo i dont want to touch swift app for now add this to todo

#46 assistant
Understood. I'll stop the build, undo my Swift and privacy-copy edits, and add the fix to the release todo instead.

I'm reverting my Swift edits in AppAnalytics, ShellMapLayer, and LegalDocuments, and I'm checking whether git checkout is safe for those files since none of them show as modified. I'd rather undo my changes with precise replacements to avoid clobbering anything else. I also need to stop the build, and I'm wondering whether the privacy site and docs changes should be reverted too, since the website's privacy text may now be out of date.

I'm also weighing whether the privacy page and policy doc need reverting, since the website claims screenshots that the unchanged app no longer produces. Neither of those files shows as modified, so I'd keep any fix to precise edits, then note the follow-up in the release todo.

#47 -> $ kill 73220 2>/dev/null; pkill -f "xcodebuild -scheme Go Transit-Tracker" 2>/dev/null; cd "/Users/harryoluarry/Go Transit-Tracker" && perl -0pi -e 's| // Wireframe mode skips every frame when the root controller is a UIHostingController,\n // so a SwiftUI app never sends the initial full snapshot and replays can.t play.\n config.sessionReplayConfig.screenshotMode = true| config.sessionReplayConf…

#48 -> read /Users/harryoluarry/Go Transit-Tracker/docs/next-app-release-todo.md

#49 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && git diff --stat -- "Go Transit-Tracker/Services/AppAnalytics.swift" "Go Transit-Tracker/Views/Shell/ShellMapLayer.swift" "Go Transit-Tracker/Support/Core/LegalDocuments.swift" site/web/legal/privacy/index.html docs/app-store/privacy-policy.md; pgrep -fl xcodebuild || echo "no build running"

#50 assistant
All five files are back to their original state, and the build is stopped. Adding the todo entry now:

The diff came back empty, so everything was reverted, and the build has stopped with only the MCP servers still running. Next I'm adding the todo.

#51 -> edit /Users/harryoluarry/Go Transit-Tracker/docs/next-app-release-todo.md

#52 -> edit /Users/harryoluarry/Go Transit-Tracker/memory.md

#53 assistant
I've put the fix in `docs/next-app-release-todo.md` and undone everything I'd changed. The Swift app, the website privacy page and the App Store privacy doc are back to how they were, and I stopped the build.

**Why no recordings play:** replay is set to wireframe mode in `AppAnalytics.swift`. In the PostHog iOS SDK version you're on, wireframe mode doesn't work with SwiftUI. When the app's main screen is SwiftUI, which yours is, the SDK skips taking a picture of the screen on every frame. So the first screen snapshot never gets made, and only taps and session details reach PostHog. Recordings won't play until the app changes.

**The new todo section covers:**
- Switching replay to screenshot mode. Your current text and image masking still applies in that mode.
- Masking the map in `ShellMapLayer.swift`. It shows the rider's blue location dot, and your privacy policy says precise location is never sent.
- Checking other screens for anything that wouldn't be masked.
- Updating the "wireframe" wording in the in-app privacy text, the website privacy page and `docs/app-store/privacy-policy.md`, and rechecking the App Store privacy answers.
- Recording a test session on a device to confirm it plays and that text, images and the map are hidden.

I also added a dated note to `memory.md` saying this fix is waiting in the todo.

#54 assistant
That notice is just the simulator build ending because I stopped it when you asked me to leave the Swift app alone. Nothing else is needed: my code changes were already undone before it stopped, and the replay fix is waiting in `docs/next-app-release-todo.md`.
