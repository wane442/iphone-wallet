#!/usr/bin/env python3
"""Replay card notifications from the earlier iphone-alert-backup archive.
Use the original UUID/time. Never read Telegram history or change the backup files.
"""
import argparse, json, os, sqlite3, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urlsplit

p=argparse.ArgumentParser()
p.add_argument("archive",type=Path)
p.add_argument("--since",required=True,help="Earliest archive folder date YYYY-MM-DD (KST)")
p.add_argument("--state",type=Path,required=True)
p.add_argument("--url",required=True,help="HTTPS origin or http://127.0.0.1:8788 for colocated server")
p.add_argument("--apps",required=True,help="Comma-separated exact card app names")
a=p.parse_args()
token=os.environ.get("INGEST_TOKEN","")
url=urlsplit(a.url)
if len(token)<32 or not (url.scheme=="https" or (url.scheme=="http" and url.hostname=="127.0.0.1")) or not url.hostname:
    p.error("Set INGEST_TOKEN and use HTTPS or localhost")
start=datetime.strptime(a.since,"%Y-%m-%d").date()
if not a.archive.is_dir():p.error("Archive folder missing")
a.state.parent.mkdir(parents=True,exist_ok=True)
os.umask(0o077)
db=sqlite3.connect(a.state,timeout=30)
db.execute("CREATE TABLE IF NOT EXISTS sent (uuid TEXT PRIMARY KEY)")
apps={x.strip().casefold() for x in a.apps.split(",") if x.strip()}
sent=skipped=failed=0
for f in sorted(a.archive.glob("*/*/*/*.json")):
    try:
        day=datetime.strptime("/".join(f.relative_to(a.archive).parts[:3]),"%Y/%m/%d").date()
        if day<start: continue
        data=json.loads(f.read_text())
        if str(data.get("app","")).strip().casefold() not in apps: continue
        eid=data["event_id"]
        happened=datetime.fromisoformat(data["occurred_at"].replace("Z","+00:00"))
        # Give the direct shortcut five minutes to start the Live Activity first.
        if happened.tzinfo is None or datetime.now(timezone.utc)-happened<timedelta(minutes=5):continue
        if db.execute("SELECT 1 FROM sent WHERE uuid=?",(eid,)).fetchone():
            skipped+=1;continue
        req=urllib.request.Request(a.url.rstrip("/")+"/v1/events",data=json.dumps(data).encode(),headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"},method="POST")
        with urllib.request.urlopen(req,timeout=10) as r: result=json.load(r)
        if result.get("status") not in ("stored","duplicate") or result.get("event_id")!=eid: raise RuntimeError("Unexpected acknowledgement")
        db.execute("INSERT OR IGNORE INTO sent VALUES (?)",(eid,));db.commit();sent+=1
    except (OSError,ValueError,KeyError,RuntimeError,urllib.error.URLError):
        failed+=1
print(f"imported={sent} skipped={skipped} failed={failed}") # no raw notification text
db.close()
raise SystemExit(1 if failed else 0)
