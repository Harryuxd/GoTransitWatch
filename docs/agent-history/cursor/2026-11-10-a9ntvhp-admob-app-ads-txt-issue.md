---
provider: cursor
id: 105e2433-627a-4e72-972e-3959b77ed7f7
handle: a9ntvhp
title: "AdMob app-ads.txt issue"
branch: 
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-11-10T22:48:00.000Z
updated: 2026-11-10T22:51:02.331Z
messages: 28
---
# AdMob app-ads.txt issue (cursor a9ntvhp)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-11-10T22:48:00.000Z
updated: 2026-11-10T22:51:02.331Z

#0 user 2026-11-10 22:48
admob is saying this, i already published to app store so i cant do code changes for now;We couldn't verify GO transit watch (iOS)
Review and fix any app-ads.txt issues, then check the app-ads.txt for updates. We'll verify that the app-ads.txt is found and formatted correctly.
Verification issues
What happened
You may have set up an app-ads.txt file, but your details don't match the information in your AdMob account.

What you can do
Open the following app-ads.txt setup instructions and review each step.
Open your app-ads.txt file, and make sure that your information is correct.
After you publish the revised file to your developer website, check for updates.
Need help with app-ads.txt?
Troubleshoot and fix issues in your app-ads.txt file.
App-ads.txt setup instructions
Make sure you've created an app-ads.txt file using the spec provided by IAB Tech Lab.
Copy and paste the following code snippet into your app-ads.txt file:
google.com, pub-8904155467163897, DIRECT, f08c47fec0942fa0
Publish your app-ads.txt on the root of your developer website (for example, sampledomain.com/app-ads.txt).
Make sure the domain is entered exactly as listed on Google Play or the App Store.

Crawl your app-ads.txt file to verify your app. We'll do a few checks to make sure that the app-ads.txt is found and formatted correctly. This typically takes a few moments, but sometimes takes longer.

#1 assistant
AdMob is failing on the website file, so the App Store build can stay as it is. I’ll check which domain the store lists and whether `app-ads.txt` on that site matches the publisher ID they gave you.

#2 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#3 -> glob **/app-ads.txt

#4 -> grep app-ads|developer website|marketingUrl|supportUrl|pub-8904155467163897 in /Users/harryoluarry/Go Transit-Tracker

#5 -> read /Users/harryoluarry/Go Transit-Tracker/site/web/app-ads.txt

#6 -> read /Users/harryoluarry/Go Transit-Tracker/docs/app-store/admob-release-readiness.md

#7 -> grep gotrainwatch|gotransitwatch|developerWebsite|marketingURL|supportURL|app-ads in /Users/harryoluarry/Go Transit-Tracker

#8 assistant
The snippet in the repo already matches AdMob. Next I’ll check what the App Store lists as the developer site and what that URL actually serves.

#9 -> GetDynamicTools {"namespace":"cursor","toolName":"WebFetch"}

#10 -> grep Marketing URL|Support URL|developer website|gotrainwatch\.ca|gotransitwatch\.ca in /Users/harryoluarry/Go Transit-Tracker/docs

#11 -> cursor.WebFetch {"url":"https://gotransitwatch.ca/app-ads.txt"}

#12 -> cursor.WebFetch {"url":"https://gotrainwatch.ca/app-ads.txt"}

#13 -> cursor.WebSearch {"search_term":"GO transit watch App Store developer website gotrainwatch","explanation":"Find the exact developer website domain listed on the App Store listing AdMob crawls."}

#14 -> $ curl -sI "https://gotransitwatch.ca/app-ads.txt"; echo "---- BODY ----"; curl -sD - "https://gotransitwatch.ca/app-ads.txt" | head -n 40; echo; echo "==== gotrainwatch ===="; curl -sI "https://gotrainwatch.ca/app-ads.txt"; echo "---- BODY ----"; curl -sD - "https://gotrainwatch.ca/app-ads.txt" | head -n 40; echo; echo "==== www variants ===="; curl -sI "https://www.gotransitwatch.ca/app-ads.txt…

#15 -> glob site/web/{_headers,_redirects,robots.txt,ads.txt}

#16 -> $ python3 - <<'PY' import urllib.request url='https://gotransitwatch.ca/app-ads.txt' req=urllib.request.Request(url) with urllib.request.urlopen(req) as r: data=r.read() print('len', len(data)) print(repr(data)) PY echo "==== UAs ====" for ua in "Google-adstxt" "Mediapartners-Google" "AdsBot-Google (+http://www.google.com/adsbot.html)" "Googlebot" "Mozilla/5.0 (compatible; Google-adstxt; +https:/…

#17 -> $ curl -sL -A "Mozilla/5.0" "https://apps.apple.com/ca/app/go-transit-watch/id6761866826" | python3 -c " import sys,re html=sys.stdin.read() print('len', len(html)) # find website-ish links for m in re.findall(r'https?://[^\"\']+', html): if any(x in m for x in ['gotrain','gotransit','fatukasi','privacy','terms','ads','developer']): print(m[:200]) print('--- developer website labels ---') for pat…

#18 -> read /Users/harryoluarry/Go Transit-Tracker/site/web/_headers

#19 -> read /Users/harryoluarry/Go Transit-Tracker/site/web/robots.txt

#20 assistant
The file on `gotransitwatch.ca` already has the right publisher line. I’ll check whether Cloudflare is challenging Google’s crawler, which is a common reason AdMob still reports a mismatch.

#21 -> GetDynamicTools {"namespace":"user-cloudflare","pattern":"bot|zone|waf|ruleset|setting"}

#22 -> cursor.WebFetch {"url":"https://support.google.com/admob/answer/9675354?hl=en"}

#23 -> grep app-ads|developer website|Bot Fight|admob in /Users/harryoluarry/Go Transit-Tracker/docs

#24 -> $ # See if wrangler/cf token can read bot settings without MCP ls -la ~/.wrangler 2>/dev/null | head -5 # Don't print secrets. Just see if a token exists and can list zones. if [ -n "$CLOUDFLARE_API_TOKEN" ]; then echo "env token set"; else echo "no CLOUDFLARE_API_TOKEN"; fi # wrangler whoami doesn't print tokens (command -v wrangler; command -v npx) >/dev/null npx --yes wrangler whoami 2>&1 | he…

#25 -> $ curl -sL -A "Mozilla/5.0" "https://apps.apple.com/ca/app/go-transit-watch/id6761866826" | python3 -c " import sys,re html=sys.stdin.read() idx=html.find('Developer Website') print('count', html.count('Developer Website')) while idx!=-1: print('---', idx) print(html[max(0,idx-400):idx+200].replace('\n',' ')[:700]) print() idx=html.find('Developer Website', idx+1) if idx>0 and html[:idx].count('D…

#26 -> cursor.WebFetch {"url":"https://support.google.com/admob/answer/9363762?hl=en"}

#27 assistant
The app-ads.txt file is already correct, so this does not need an App Store update.

AdMob looks up the **Developer Website** on the live listing, which is [https://gotransitwatch.ca](https://gotransitwatch.ca). That domain serves the exact line AdMob asked for:

`google.com, pub-8904155467163897, DIRECT, f08c47fec0942fa0`

It is at [https://gotransitwatch.ca/app-ads.txt](https://gotransitwatch.ca/app-ads.txt), returned as plain text, with no redirect to another site. Google’s crawler user agents get that same line.

The listing only went live yesterday, and AdMob often keeps this “details don’t match” message until it recrawls. In AdMob:

1. Open **Apps → GO transit watch (iOS)** and confirm the store link is `https://apps.apple.com/app/id6761866826`.
2. Open **app-ads.txt** and click **Check for updates**.

Google says that recrawl can take up to 24 hours. The file itself does not need another edit.
