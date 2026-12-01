---
provider: cursor
id: 52bcc927-30d2-478a-8900-ef8cc7d1453a
handle: dxb7sqg
title: "Vercel Pro upgrade"
branch: 
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-11-30T23:36:00.000Z
updated: 2026-12-01T00:21:47.958Z
messages: 137
---
# Vercel Pro upgrade (cursor dxb7sqg)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-11-30T23:36:00.000Z
updated: 2026-12-01T00:21:47.958Z

#0 user 2026-11-30 23:36
whats up with my vercel, i hit 100% usage and just had to pay for pro
/vercel-agent

#1 assistant
I'll look at your Vercel usage and what pushed you to 100% so we can see why Pro kicked in. First I'm loading the project notes and the Vercel tools.

#2 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#3 -> GetDynamicTools {"namespace":"plugin-vercel-vercel"}

#4 -> glob **/vercel*/**/*SKILL.md in /Users/harryoluarry/.cursor/plugins/cache/cursor-public/vercel

#5 assistant
Vercel’s dashboard connection needs a sign-in before I can see the usage that hit the cap. I’ll connect that and pull what this project actually runs on Vercel.

#6 -> plugin-vercel-vercel.mcp_auth {}

#7 -> grep Vercel|usage|Hobby|Pro plan|bandwidth|function invocations in /Users/harryoluarry/Go Transit-Tracker/memory.md

#8 -> read /Users/harryoluarry/.cursor/plugins/cache/cursor-public/vercel/3b472643cbb1a42479d99b0c9a1d27b8bc84aaa7/skills/vercel-cli/SKILL.md

#9 -> GetDynamicTools {"namespace":"plugin-vercel-vercel"}

#10 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#11 -> grep "tool": "(list_teams|get_usage|get_billing|list_projects|get_project|web_analytics|get_runtime_logs|list_deployments|check_domain)" in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#12 -> grep usage|billing|invoice|spend|hobby|fluid|cpu in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#13 -> grep "tool": ".*(usage|billing|observability|metric).* in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#14 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#15 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#16 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#17 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#18 -> grep "tool": ".*(usage|invoice|plan|subscription|spend|quota|limit).* in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#19 assistant
The notes already point at the minute cron burning Hobby’s Active CPU allowance. I’ll pull the live billing and usage numbers to confirm what actually hit 100%.

#20 -> plugin-vercel-vercel.list_teams {"limit":20}

#21 -> plugin-vercel-vercel.list_billing_charges {"from":"2026-11-01T00:00:00.000Z","to":"2026-12-01T00:00:00.000Z","teamId":"team_aPdG0HOalodvQNgUUBWXhCcI"}

#22 -> plugin-vercel-vercel.get_observability_schema {}

#23 -> plugin-vercel-vercel.list_projects {"teamId":"team_aPdG0HOalodvQNgUUBWXhCcI"}

#24 -> grep "tool": "authorize_team in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/3fa6ec96-1433-4006-a310-1321edac7a5c.txt

#25 -> plugin-vercel-vercel.authorize_team_access {"teamId":"team_aPdG0HOalodvQNgUUBWXhCcI"}

#26 -> glob **/.vercel/project.json in /Users/harryoluarry/Go Transit-Tracker

#27 -> $ vercel whoami && vercel teams ls && vercel project ls --scope harry-ux 2>&1 | head -80

#28 assistant
The CLI is already signed in and the team is on Pro. I’ll pull November charges and which projects used the allowance.

#29 -> $ vercel api --help 2>&1 | head -40; echo "---"; vercel --help 2>&1 | rg -i "usage|billing|metric|invoice" || true

#30 -> $ vercel usage --help

#31 -> $ vercel usage --scope harry-ux --json

#32 -> $ vercel usage --scope harry-ux --group-by project --json

#33 -> $ vercel contract --scope harry-ux 2>&1 | head -200

#34 -> $ vercel usage --scope harry-ux --since 2026-11-01 --until 2026-11-29 --json | python3 -c ' import json,sys d=json.load(sys.stdin) print("period", d.get("period")) print("credit", d.get("creditBalance")) print("total", d.get("totals")) for s in d.get("services",[]): q=s.get("quantity") or 0 c=s.get("cost") or 0 if q or c: print(f"{s[\"name\"]}: qty={q} {s.get(\"unit\",\"\")} cost={c:.4f} included…

#35 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/bfc0552b-e2b0-4f57-907c-aa1398e09735.txt

#36 -> $ vercel usage --scope harry-ux --since 2026-11-01 --until 2026-11-29 --json > /tmp/vercel-nov.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-nov.json")) print("period", d.get("period")) print("credit", d.get("creditBalance")) print("total", d.get("totals")) rows=[] for s in d.get("services",[]): q=s.get("quantity") or 0 c=s.get("cost") or 0 if q or c: rows.append((c, s["name"]…

#37 -> $ vercel usage --scope harry-ux --since 2026-11-01 --until 2026-11-29 --group-by project --json > /tmp/vercel-nov-proj.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-nov-proj.json")) print("period", d.get("period")) print("total", d.get("totals")) data=d.get("groupBy",{}).get("data",[]) rows=[] for p in data: services=p.get("services") or [] cost=sum((s.get("cost") or 0) for s …

#38 -> $ vercel usage --scope harry-ux --since 2026-11-01 --until 2026-11-29 --breakdown daily --json > /tmp/vercel-nov-daily.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-nov-daily.json")) print("keys", d.keys()) # find structure bd=d.get("breakdown") or d.get("data") or d if isinstance(bd, dict): print("breakdown keys", list(bd.keys())[:20]) data=bd.get("data") or bd.get("periods")…

#39 -> GetDynamicTools {"namespace":"cursor","toolName":"WebSearch"}

#40 -> cursor.WebSearch {"search_term":"Vercel Hobby plan included usage limits 2026 Fluid Active CPU observability events 100% paused","explanation":"Find which Hobby included quota hits 100% and forces a Pro upgrade."}

#41 -> $ python3 << 'PY' import json d=json.load(open("/tmp/vercel-nov-daily.json")) days=d["breakdown"]["data"] keys=["Fluid Active CPU","Observability Events","Function Invocations","Build CPU Minutes","Fluid Provisioned Memory","Fast Data Transfer","Fast Origin Transfer","CDN Requests"] print(f"{'day':12} " + " ".join(f"{k[:18]:>18}" for k in keys)) cpu=obs=inv=0 for day in days: sm={s["name"]:s for …

#42 -> grep Hobby|4 hour|paused|Build|100%|included in /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/73615514-bc59-4af3-86cd-60ab8343af8e.txt

#43 -> $ vercel ls go-tracker-live-activity --scope harry-ux --prod 2>&1 | head -40; echo "===="; vercel inspect go-tracker-live-activity.vercel.app --scope harry-ux 2>&1 | head -50

#44 -> $ vercel usage --scope harry-ux --since 2026-10-01 --until 2026-10-31 --json > /tmp/vercel-oct.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-oct.json")) print("period", d.get("period")) print("total", d.get("totals")) for s in d.get("services",[]): q=s.get("quantity") or 0 c=s.get("cost") or 0 if q or c: name=s["name"] if name in ("Pro","Observability Plus","Flat Rate CDN 1M",…

#45 -> $ vercel usage --scope harry-ux --since 2026-11-20 --until 2026-11-30 --breakdown daily --json > /tmp/vercel-late.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-late.json")) print("period", d["period"]) for day in d["breakdown"]["data"]: sm={s["name"]:s for s in day["services"]} cpu=(sm.get("Fluid Active CPU") or {}).get("quantity") or 0 inv=(sm.get("Function Invocations") or {…

#46 -> $ vercel usage --scope harry-ux --since 2026-11-27 --until 2026-11-28 --json > /tmp/vercel-27.json && python3 << 'PY' import json d=json.load(open("/tmp/vercel-27.json")) print("period", d["period"], "total", d["totals"]) for s in d["services"]: q=s.get("quantity") or 0 c=s.get("cost") or 0 if q or c: print(s["name"], q, s.get("unit"), round(c,4)) PY

#47 -> $ vercel logs --help 2>&1 | head -60

#48 -> $ vercel logs requests --project go-tracker-live-activity --scope harry-ux --since 2026-11-22T00:00:00Z --until 2026-11-30T23:00:00Z --limit 30 --query "requestPath:/api/cron/poll" --json 2>&1 | python3 -c ' import sys,json n=0 statuses={} days={} for line in sys.stdin: line=line.strip() if not line: continue try: o=json.loads(line) except Exception: print(line[:300]); continue if o.get("type")==…

#49 -> $ vercel logs requests --project go-tracker-live-activity --scope harry-ux --since 2026-11-22T00:00:00Z --until 2026-11-23T06:00:13Z --limit 15 --query "requestPath:/api/cron/poll" --json 2>/dev/null | python3 << 'PY' import sys, json from collections import Counter c=Counter(); days=Counter(); samples=[] for line in sys.stdin: line=line.strip() if not line: continue o=json.loads(line) if o.get("…

#50 -> $ vercel logs requests --project go-tracker-live-activity --scope harry-ux --since 2026-11-22T20:00:00Z --until 2026-11-23T06:05:00Z --limit 20 --query "requestPath:/api/cron/poll" --json > /tmp/cron-logs.jsonl 2>/tmp/cron-logs.err; python3 << 'PY' import json from collections import Counter c=Counter(); hours=Counter(); samples=[] summary=None for line in open("/tmp/cron-logs.jsonl"): line=line.…

#51 -> $ vercel api list 2>&1 | rg -i "event|usage|billing|plan" | head -80

#52 -> $ vercel api "/v3/events?limit=50&teamId=team_aPdG0HOalodvQNgUUBWXhCcI&since=2026-11-20T00:00:00.000Z&withPayload=true" --raw > /tmp/events.json 2>/tmp/events.err; python3 << 'PY' import json raw=open("/tmp/events.json").read() print("err", open("/tmp/events.err").read()[:400]) print("head", raw[:200]) try: d=json.loads(raw) except Exception as e: print("parse fail", e) raise SystemExit events=d.…

#53 -> $ python3 << 'PY' import json, datetime raw=json.load(open("/tmp/events.json")) # already have recent. fetch isn't here. print plan event time for e in raw["events"]: if e.get("type")=="plan": ts=e.get("createdAt") or e.get("created") # find time field print("plan keys", e.keys()) for k,v in e.items(): if k!="payload" and k!="text": print(k, v) print("text", e.get("text")) print("payload", json.d…

#54 -> $ python3 -c ' import datetime print(datetime.datetime.utcfromtimestamp(1796079865.360)) print(datetime.datetime.fromtimestamp(1796079865.360)) '

#55 -> $ vercel api "/v1/events/types" --raw 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); types=d if isinstance(d,list) else d.get("types") or d.get("data") or d; items=types if isinstance(types,list) else list(types)[:1] print(type(d), list(d)[:8] if isinstance(d,dict) else "list") s=json.dumps(d) import re for m in sorted(set(re.findall(r"[a-z0-9_-]*(pause|limit|usage|plan|block|…

#56 -> $ python3 << 'PY' import json d=json.load(open("/dev/stdin")) if False else None PY vercel api "/v1/events/types" --raw > /tmp/etypes.json python3 << 'PY' import json d=json.load(open("/tmp/etypes.json")) types=d["types"] for t in types: name=t if isinstance(t,str) else t.get("type") or t.get("name") or str(t) blob=json.dumps(t).lower() if any(k in blob for k in ("pause","limit","usage","plan","b…

#57 -> $ vercel api "/v3/events?limit=100&teamId=team_aPdG0HOalodvQNgUUBWXhCcI&since=2026-10-01T00:00:00.000Z&types=project-paused,project-unpaused,deployment-creation-blocked,plan,team-paid-invoice,spend-created&withPayload=true" --raw > /tmp/pause-events.json 2>/tmp/pause-events.err python3 << 'PY' import json, datetime err=open("/tmp/pause-events.err").read() print("err", err[:300]) d=json.load(open(…

#58 -> read /Users/harryoluarry/.cursor/projects/Users-harryoluarry-Go-Transit-Tracker/agent-tools/73615514-bc59-4af3-86cd-60ab8343af8e.txt

#59 -> grep LA_CRON_AGGRESSIVE|waitUntil|pollSignature|cron in /Users/harryoluarry/Go Transit-Tracker/live-activity-server

#60 -> $ python3 << 'PY' import json, datetime # October daily CPU to explain the earlier Pro stint, and confirm Nov 23 cliff aligns with downgrade import subprocess, os print("downgrade check done") PY # charges since the downgrade aren't available as hobby. Show today's burn rate vs credit. python3 << 'PY' import json d=json.load(open("/tmp/vercel-nov.json")) # already know. Compute hours per day Nov …

#61 -> $ vercel api "/v1/billing/charges?from=2026-10-01T00:00:00.000Z&to=2026-12-01T00:00:00.000Z&teamId=team_aPdG0HOalodvQNgUUBWXhCcI" --raw > /tmp/charges.json 2>/tmp/charges.err python3 << 'PY' import json err=open("/tmp/charges.err").read() print("err", err[:400]) raw=open("/tmp/charges.json").read() print("len", len(raw), "head", raw[:300]) d=json.loads(raw) print(d.keys() if isinstance(d, dict) e…

#62 -> $ python3 << 'PY' import json from collections import defaultdict by=defaultdict(lambda: [0.0, 0.0, 0.0]) # billed, effective, qty months=defaultdict(float) n=0 pro_rows=[] with open("/tmp/charges.json") as f: for line in f: line=line.strip() if not line: continue o=json.loads(line) n+=1 name=o.get("ServiceName") or o.get("ChargeDescription") or "?" billed=float(o.get("BilledCost") or 0) eff=floa…

#63 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/api/cron/poll.ts

#64 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/favourite-alert-poller.ts

#65 -> $ curl -sS -o /dev/null -w "poll %{http_code} time %{time_total}\n" -m 20 "https://go-tracker-live-activity.vercel.app/api/cron/poll"

#66 assistant
You upgraded yourself from Hobby to Pro at 6:04pm today, from your phone. The thing that ran out was Hobby’s **4 hours of Active CPU** for the month, and almost all of it is the live-activity cron.

## What happened

This is the second flip this fall:

- **Oct 22:** Hobby → Pro
- **Nov 23, 1:00am:** Pro → Hobby
- **Today, 6:04pm:** Hobby → Pro again

Hobby includes 4 Active CPU hours a month. Past that, Vercel pauses the project until you upgrade or 30 days pass. Downgrading on Nov 23 did not start a fresh 4 hours. November’s usage still counted.

`go-tracker-live-activity` is the whole story. The other seven projects together used about **0.003 CPU hours** in November.

| Period | Active CPU | What it was |
|---|---|---|
| Nov 1–8 | ~0.04 h/day | One poll a minute |
| Nov 12–22 | ~0.16 h/day | Favourite-alert polling added on top of the same cron |
| Nov 1–22 total | **2.26 h** | Already more than half of Hobby’s 4 h |
| Nov 29 | ~90% of 4 h | What the dashboard showed when the CPU cut went in |
| Today | 100% | The last day and a half crossed the cap |

The cron is cron-job.org hitting `/api/cron/poll` every minute. Each Upstash call in that function costs a few milliseconds of CPU, and the favourite-alert pass was doing ~200 of those a minute. The Nov 29 change skips that pass when alerts and subscriptions are unchanged. It landed too late to stay under 4 hours through the 30th.

The production function is serving again. An unauthenticated hit to `/api/cron/poll` returns **401**, which is the normal auth gate, not a paused deployment.

## What Pro costs at this traffic

Pro is **$20 a month**, and that includes a **$20 usage credit**. Since the upgrade a few hours ago the team has used **$0.03** of it (0.07 CPU hours, about 1,300 invocations).

At the mid-November burn, a full month of this cron is on the order of **a dollar of CPU**, plus a few dollars of Observability events if that stays on. That fits inside the credit. The $20 plan is the bill. The other sites are not.

Request logs are blank from the Nov 23 downgrade until today because Hobby does not keep Observability Plus. That gap is retention, not proof the cron was off.

#67 user 2026-11-30 23:47
what was eating up usage from our features

#68 assistant
The cron was the usage, but several features run inside that one minute job. I’ll split the CPU across those features so we can see which ones actually burned the allowance.

#69 -> read /Users/harryoluarry/Go Transit-Tracker/memory.md

#70 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/api/cron/poll.ts

#71 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/cron-mode.ts

#72 -> $ vercel metrics --help 2>&1 | head -80

#73 -> $ vercel metrics schema --scope harry-ux 2>&1 | rg -i "function|cpu|fluid|invocation|duration" | head -60

#74 -> grep ^(export )?(async )?function |await run|await collect|favourite|station|closure|union|qa|history|session in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/poll-runner.ts

#75 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/poll-runner.ts

#76 -> $ vercel metrics vercel.function_invocation.function_cpu_time_ms --scope harry-ux --project go-tracker-live-activity --since 2026-11-01 --until 2026-11-23 --group-by route --aggregation sum --limit 20 --json > /tmp/cpu-routes.json 2>/tmp/cpu-routes.err echo "ERR $(head -c 400 /tmp/cpu-routes.err)" python3 << 'PY' import json raw=open("/tmp/cpu-routes.json").read() print(raw[:400]) try: d=json.loa…

#77 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/station-dashboard.ts

#78 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/external-history.ts

#79 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/planned-closures.ts

#80 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/union-platforms.ts

#81 -> $ python3 << 'PY' import json d=json.load(open("/tmp/cpu-routes.json")) print("summary:") rows=[] for s in d["summary"]: # print keys rows.append(s) print("keys", rows[0].keys() if rows else None) for s in rows: route=s.get("route") val=s.get("value") or s.get("sum") or s.get("vercel.function_invocation.function_cpu_time_ms") # dump short interesting={k:v for k,v in s.items() if k!="route"} print…

#82 -> grep CADENCE|cadence|ex: 5|REFRESH|throttle|set\( in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/station-dashboard.ts

#83 -> grep qaShadowEnabled|QA_SHADOW|CADENCE|ex: in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/qa-runner.ts

#84 -> $ vercel metrics vercel.function_invocation.function_cpu_time_ms --scope harry-ux --project go-tracker-live-activity --since 2026-11-01 --until 2026-11-23 --granularity 1d --group-by route --aggregation sum --limit 15 --json > /tmp/cpu-daily.json 2>/tmp/cpu-daily.err echo ERR:$(head -c 200 /tmp/cpu-daily.err) python3 << 'PY' import json d=json.load(open("/tmp/cpu-daily.json")) # data is time seri…

#85 -> $ vercel metrics vercel.function_invocation.count --scope harry-ux --project go-tracker-live-activity --since 2026-11-01 --until 2026-11-23 --group-by route --aggregation sum --limit 20 --json > /tmp/inv-routes.json python3 << 'PY' import json d=json.load(open("/tmp/inv-routes.json")) for s in d["summary"]: keys=[k for k in s if k!="route"] print(f"{s['route']:28} {s[keys[0]]:,.0f}") PY

#86 -> $ python3 << 'PY' import json from collections import defaultdict d=json.load(open("/tmp/cpu-daily.json")) by=defaultdict(lambda: defaultdict(float)) for row in d["data"]: day=row["timestamp"][:10] route=row["route"] ms=row.get("vercel_function_invocation_function_cpu_time_ms_sum") or 0 by[day][route]+=ms routes=["/api/cron/poll","/api/stations","/api/alert-subscriptions","/api/stations/history",…

#87 -> $ git log --since=2026-11-08 --until=2026-11-23 --pretty=format:'%ad %h %s' --date=short -- live-activity-server | head -80

#88 -> grep 2026-11-1[0-9]|favourite alert|station dashboard|station observation in /Users/harryoluarry/Go Transit-Tracker/memory.md

#89 -> $ git log -S 'runFavouriteAlertPoll' --pretty=format:'%ad %h %s' --date=short -- live-activity-server | head -20 echo "---- station collect ----" git log -S 'collectStationObservations' --pretty=format:'%ad %h %s' --date=short -- live-activity-server | head -15 echo "---- qa ----" git log -S 'runShadowQATick' --pretty=format:'%ad %h %s' --date=short -- live-activity-server | head -10 echo "---- c…

#90 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/station-dashboard.ts

#91 -> $ git show 3572ebd --stat | head -40 echo "==== poll runner diff stat vs parent for favourite ====" git log -S 'listAlertSubscriptions' --pretty=format:'%ad %h %s' --date=short -- live-activity-server/lib | head -15

#92 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/qa-runner.ts

#93 -> grep listSubscriptions|for \(const|redis\.(get|mget) in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/favourite-alert-poller.ts

#94 -> $ # sample one high-CPU hour if logs still exist vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since 2026-11-20T16:00:00Z --until 2026-11-20T16:10:00Z --limit 200 --query "requestPath:/api/cron/poll" --json > /tmp/poll-logs.jsonl 2>/tmp/poll-logs.err python3 << 'PY' import json from collections import Counter err=open("/tmp/poll-logs.err").read()[:400] print("err", err…

#95 -> $ python3 << 'PY' import json for line in open("/tmp/poll-logs.jsonl"): o=json.loads(line) if o.get("type")=="summary": continue data=o.get("data") or o msg=data.get("message") or "" ts=(data.get("timestamp") or "")[11:19] print(ts, msg[:220]) PY

#96 -> $ git log -1 --before=2026-11-21 --pretty=format:'%h %ad %s' --date=short -- live-activity-server/lib/favourite-alert-poller.ts live-activity-server/lib/alert-subscription-store.ts echo # how many redis ops in the Nov 20 poller git show $(git log -1 --before=2026-11-21 --pretty=%H -- live-activity-server/lib/favourite-alert-poller.ts):live-activity-server/lib/favourite-alert-poller.ts | rg -n "re…

#97 -> grep TICK_BUDGET|fetchActiveTrains|requests\(\) in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/qa-runner.ts

#98 -> $ git show a48e556:live-activity-server/lib/alert-subscription-store.ts | sed -n '40,120p'

#99 -> $ vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since 2026-11-09T16:00:00Z --until 2026-11-09T16:08:00Z --limit 50 --query "requestPath:/api/cron/poll" --json > /tmp/poll-nov9.jsonl 2>/tmp/poll-nov9.err python3 << 'PY' import json print("err", open("/tmp/poll-nov9.err").read()[:200]) n=0 for line in open("/tmp/poll-nov9.jsonl"): o=json.loads(line) if o.get("type")=="su…

#100 -> $ vercel metrics vercel.function_invocation.count --scope harry-ux --project go-tracker-live-activity --since 2026-11-10 --until 2026-11-23 --group-by route --limit 15 --json > /tmp/inv.json 2>/tmp/inv.err echo ERR:$(python3 -c 'print(open("/tmp/inv.err").read()[:500])') python3 << 'PY' import json raw=open("/tmp/inv.json").read() d=json.loads(raw) if "error" in d: print(d["error"]) else: print("…

#101 -> $ # one minute sample Nov 13 when CPU doubled vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since 2026-11-13T22:00:00Z --until 2026-11-13T22:06:00Z --limit 40 --query "requestPath:/api/cron/poll" --json > /tmp/poll-nov13.jsonl python3 << 'PY' import json for line in open("/tmp/poll-nov13.jsonl"): o=json.loads(line) if o.get("type")=="summary": print("returned", (o.get(…

#102 -> $ for spec in "2026-11-14T18:00:00Z 2026-11-14T18:04:00Z" "2026-11-16T18:00:00Z 2026-11-16T18:04:00Z" "2026-11-18T18:00:00Z 2026-11-18T18:04:00Z" "2026-11-22T18:00:00Z 2026-11-22T18:04:00Z"; do set -- $spec echo "===== $1 =====" vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since "$1" --until "$2" --limit 30 --query "requestPath:/api/cron/poll" --json 2>/dev/null | pyt…

#103 -> $ vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since 2026-11-16T18:00:00Z --until 2026-11-16T18:05:00Z --limit 20 --query "requestPath:/api/cron/poll" --json > /tmp/poll-16.jsonl 2>/tmp/poll-16.err echo ERR:$(head -c 300 /tmp/poll-16.err) python3 << 'PY' import json n=0 for line in open("/tmp/poll-16.jsonl"): o=json.loads(line) if o.get("type")=="summary": print("sum"…

#104 assistant
The allowance was Active CPU inside `go-tracker-live-activity`. From Nov 1–22, Vercel’s per-route numbers put **2.2 hours** on these functions. The cron is 90% of that. Rider-facing screens are not.

| Feature | CPU | What it actually did |
|---|---|---|
| Minute cron `/api/cron/poll` | **1.98 h** | One job a minute, several features inside it |
| Station board reads `/api/stations` | **0.17 h** | The app opening the live station dashboard, 2,178 calls from Nov 10 |
| Favourite-alert registration | 0.02 h | Phones saving a subscription, 2,771 calls |
| Station history, weather, map token, Live Activity register, scheduled starts, data-issue reports | under 0.02 h combined | Negligible |

Nothing else on the team shows up. Closures, Union platform history, and our own train history were not in this window: closures are throttled to a few fetches a day, and the history collectors shipped Nov 23.

## Inside the cron

Before Nov 10 the cron was a flat **0.036 hours a day** (about 90 ms of CPU per minute). Logs for that week are only favourite alerts, and only **7 subscriptions**. That floor is the Live Activity poll running every minute even when almost nobody is tracking. Spread over 22 days it is about **0.8 h**. Real tracking did happen — trip 2735 was being pushed on Nov 13 — but it was one or two sessions, not the bill.

Three features turned that floor into **0.14–0.17 hours a day**:

**Station dashboard collector, from Nov 10.** Every minute it pulls the GO train feed and writes stop observations. That is the first step up, from 0.04 h/day to about 0.07 h/day, before anything else got heavy. The 0.17 h on `/api/stations` is the same feature on the read side, when the app opens Performance & Stats.

**Shadow QA, mainly Nov 13.** That evening it was shadowing **33 trips** and making **about 30 Metrolinx requests every minute** (800–1,300 ms of work per tick). By Nov 16 it was down to 2–3 trips and a handful of requests. It caused the jump that day. It is not what kept the usage high afterward.

**Favourite service alerts, the part that kept growing.** Subscriptions went **7 → 18 → 24 → 37** between Nov 9 and Nov 20. Each one was its own Redis read on every poll. CPU kept rising through Nov 22 (0.17 h that day) even while QA got cheaper. That matches the Nov 29 finding: the alert poll was on the order of a couple hundred Redis calls a minute, and each call is a few milliseconds of CPU.

Nov 23–30 is missing from the route breakdown because the team was back on Hobby and those metrics were not kept. The same cron kept firing once a minute, so those same three features used the rest of the 4 hours.

#105 user 2026-12-01 00:08
so alerts subscription eats the modt

#106 assistant
Alert subscriptions were the part that kept growing. They were not most of the CPU that ran out.

Of the **2.2 hours** measured from Nov 1–22:

- **1.98 hours** is the minute cron. About **0.8 hours** of that is the Live Activity poll by itself, the flat 0.036 hours a day from the first nine days of November, when only 7 people were subscribed and the station collector was not running yet.
- The extra hour on top of that poll is shared by three things that started mid-month: the station dashboard collector (every minute from Nov 10), shadow QA (a spike on Nov 13, about 30 Metrolinx calls a minute, then it dropped to 2–3 trips), and favourite alerts.
- Favourite alerts grew from **7 to 37** subscriptions, and each one was a separate Redis read every minute. That lines up with the daily rate creeping from 0.14 to 0.17 hours after QA had already calmed down. It is a real slice. It is behind the always-on poll and the station collector.
- Phones saving a subscription (`/api/alert-subscriptions`) were **0.02 hours**. Registering is cheap. Re-reading every subscription once a minute was the cost.

The Nov 29 change skips that re-read on minutes when the alerts and the subscription list are unchanged, which is most minutes. The poll and the station collector still run every minute. Those two are what the cron spends now.

#107 user 2026-12-01 00:10
so live activity poll is the one that eats the most, why?

#108 assistant
The poll uses the most CPU because it runs every minute whether or not anyone is tracking. I’ll trace what that empty minute still does.

#109 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/poll-runner.ts

#110 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/favourite-alert-poller.ts

#111 -> grep function sessionPollingHasStarted|function minPollIntervalMs|crucial in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/push-policy.ts

#112 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/push-policy.ts

#113 -> grep export async function listActiveSessions in /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/session-store.ts

#114 assistant
It costs the most because it wakes up **1,440 times a day**, including the hours when nobody is tracking a train. Each wake-up is small. The month is long.

A closed iPhone cannot ask GO for a new position. The Lock Screen and Dynamic Island only change when our server pushes an update, and the outside scheduler can only call `/api/cron/poll` once a minute. So the function runs all day, every day.

On an empty minute the Live Activity part itself does almost nothing. It asks Redis whether any saved trip is inside its window, and tracking does not even start until **30 minutes before departure**. With no session in that window, it does not call GO and it does not push. That check is one Redis read. The rest of the roughly **90 ms** of CPU on those early-November minutes was the function starting up, plus the favourite-alert check that shares the same request. In the first nine days of November that check was **7 subscriptions**.

Ninety milliseconds times 1,440 minutes is **0.036 hours a day**. Left running the whole month, that idle wake-up is about **0.8 hours** of the **1.98 hours** the cron used from Nov 1–22. The station collector and the heavier alert reads cost more per minute, but they were only on for the second half of the month, so their totals came out smaller.

A train that is actually being tracked does more on that same minute: fetch the trip, rebuild the Lock Screen state, and push it. Logs from the busy days show one or two of those, not a crowd. Those minutes never added up past the cost of waking the function every minute with the lights off.

#115 user 2026-12-01 00:13
what should we do

#116 assistant
The minute cron is a product requirement, so the useful cuts are the extra work it does on every wake-up. I’ll check which of those are still turned on in production.

#117 -> $ vercel env ls --scope harry-ux 2>&1 | rg -i "QA_SHADOW|LA_CRON|UNION_PLATFORM|CRON" || true

#118 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/cron-mode.ts

#119 -> read /Users/harryoluarry/Go Transit-Tracker/live-activity-server/lib/station-dashboard.ts

#120 -> $ vercel env --help 2>&1 | head -40

#121 -> $ vercel env run --help 2>&1 | head -50

#122 -> $ vercel env run -e production --scope harry-ux --project go-tracker-live-activity -- node -e 'console.log("QA_SHADOW=" + JSON.stringify(process.env.QA_SHADOW ?? null)); console.log("LA_CRON_AGGRESSIVE_FOLLOWUPS=" + JSON.stringify(process.env.LA_CRON_AGGRESSIVE_FOLLOWUPS ?? null));'

#123 -> $ vercel ls go-tracker-live-activity --scope harry-ux 2>&1 | head -8

#124 -> grep ^QA_SHADOW= in /Users/harryoluarry/Go Transit-Tracker

#125 assistant
Stay on Pro. Turning the minute cron down, or moving back to Hobby, is how this server gets paused again. The $20 plan is the bill. At the November rate the compute itself fits inside the $20 usage credit.

Three things are worth doing. The idle wake-up is not one of them.

**Turn off shadow QA in production.** `QA_SHADOW` is set on production, and the cron was running it. On Nov 13 that meant about 30 Metrolinx requests every minute, inside the same function that updates riders. Nobody in the app sees those results. Remove that variable, or set it to `0`, and redeploy.

**Leave the +15s / +30s / +45s follow-ups off.** `LA_CRON_AGGRESSIVE_FOLLOWUPS` is not set, so each cron hit runs one poll. Turning it on now that the team is Pro would run that poll four times a minute. That is the switch that used to blow the CPU allowance, for a faster Lock Screen while one or two trains are actually being tracked.

**Keep the Nov 29 alert skip.** Unchanged minutes no longer re-read every subscription. That was the part that grew from 7 people to 37 and would have been the next overrun.

The station collector still records the GO feed about once a minute so the station board can be read from cache. Stretching that to every few minutes is the only further cut that saves real CPU without making a Live Activity late. It can wait until you want the headroom. Waking the function every minute, checking Redis, and finding no train to push is about 90 ms. That is the product working as designed.

#126 user 2026-12-01 00:18
remove qa cron

#127 assistant
I'll remove the `QA_SHADOW` production variable so the cron stops running the shadow QA tick, then redeploy so it takes effect.

The simplest and safest fix is removing the QA_SHADOW production environment variable so qaShadowEnabled() returns false and the cron skips the shadow QA tick. I need to run the removal command and confirm which project the repo is actually linked to before redeploying.

Since Vercel bakes env vars into a deployment at build time, deleting the variable alone won't take effect until I redeploy. Per memory.md, I should run `vercel deploy --prod` from the repo root with Root Directory set to live-activity-server.

#128 -> $ cat .vercel/project.json 2>/dev/null; echo "---"; vercel env ls --scope harry-ux 2>&1 | rg -i "QA_SHADOW"

#129 assistant
The repo root links to go-tracker-live-activity, so I'll remove the QA_SHADOW environment variable from the production scope.

#130 -> $ vercel env rm QA_SHADOW production --scope harry-ux --yes

#131 assistant
The variable is gone. The running deployment still has the old value baked in, so I'll redeploy production to apply it. Per the project notes, the deploy runs from the repo root because the project's Root Directory is `live-activity-server`.

#132 -> $ vercel deploy --prod --scope harry-ux --yes 2>&1 | tail -25

#133 assistant
Deployed. Now I'll confirm the new build no longer sees `QA_SHADOW` and that the cron is responding, then check the logs for QA ticks dropping off.

#134 -> $ echo "poll:"; curl -sS -o /dev/null -w "%{http_code} %{time_total}s\n" -m 20 "https://go-tracker-live-activity.vercel.app/api/cron/poll" echo "env now:"; vercel env ls --scope harry-ux 2>&1 | rg -i "QA_SHADOW" || echo "QA_SHADOW absent"

#135 -> $ sleep 150 && vercel logs runtime --project go-tracker-live-activity --scope harry-ux --since 3m --limit 60 --query "requestPath:/api/cron/poll" --json 2>/dev/null | python3 -c ' import json,sys from collections import Counter c=Counter() for line in sys.stdin: o=json.loads(line) if o.get("type")=="summary": continue msg=(o.get("data") or o).get("message") or "" if not msg: continue if msg.start…

#136 assistant
Done. Shadow QA is off in production.

- Removed `QA_SHADOW` from the production environment and redeployed, so `qaShadowEnabled()` is now false and the cron skips `runShadowQATick()`.
- Live logs over the last 3 minutes show only `station-dashboard` and `favourite-alerts` running. No `[qa]` ticks, which means no more ~30-Metrolinx-calls-a-minute shadow runs inside the poll.
- The cron still answers (401 is the normal auth gate) and the Live Activity poll and alerts are untouched, so rider pushes keep working.

The env var is deleted, not just blanked, so nothing re-enables it on the next deploy. If you ever want to run QA again, set `QA_SHADOW=1` on production and redeploy. I left `LA_CRON_AGGRESSIVE_FOLLOWUPS` off, since turning it on is the other thing that spikes CPU.

Want me to log this in `memory.md` under the change log?
