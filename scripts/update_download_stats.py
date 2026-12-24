#!/usr/bin/env python3
"""Update README from GitHub release assets; optionally refresh owner-only traffic."""
import json, os, re, sys, urllib.error, urllib.request
from pathlib import Path
from datetime import datetime, timezone

REPO = "slimsetd/aksara-eprints"
README = Path(__file__).resolve().parents[1] / "README.md"
token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
headers = {"Accept":"application/vnd.github+json", "X-GitHub-Api-Version":"2022-11-28", "User-Agent":"AKSARA-download-statistics"}
if token:
    headers["Authorization"] = "Bearer " + token

def api(path):
    with urllib.request.urlopen(urllib.request.Request("https://api.github.com/repos/"+REPO+path,headers=headers),timeout=30) as r:
        return json.load(r)

assets=[]
page=1
while True:
    releases=api(f"/releases?per_page=100&page={page}")
    if not isinstance(releases,list):
        raise ValueError("Unexpected release response")
    for release in releases:
        if not release.get("draft"):
            assets.extend(release.get("assets", []))
    if len(releases)<100:
        break
    page+=1
zip_count=sum(a["download_count"] for a in assets if a["name"].lower().endswith(".zip"))
total_count=sum(a["download_count"] for a in assets)
s=README.read_text(encoding="utf-8")
start="<!-- DIFOSS-DOWNLOADS-START -->"
end="<!-- DIFOSS-DOWNLOADS-END -->"
assert s.count(start)==s.count(end)==1
prefix,tail=s.split(start,1)
body,suffix=tail.split(end,1)
now=datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")

def replace_row(label, value):
    global body
    pat=r"(?m)^\| "+re.escape(label)+r" \| [^|\n]* \|$"
    body,n=re.subn(pat,lambda _:f"| {label} | {value} |",body)
    assert n==1,label

replace_row("Source / Release ZIP Downloads",zip_count)
replace_row("Total Release Asset Downloads",total_count)
body,n=re.subn(r"(?m)^Release asset counts updated:.*$","Release asset counts updated: "+now,body)
assert n==1

# Scheduled GITHUB_TOKEN may not have access to private repository traffic.
# Preserve any prior traffic measurement rather than publishing a false zero.
try:
    clones=api("/traffic/clones")
    views=api("/traffic/views")
    traffic=(clones["count"],clones["uniques"],views["count"])
except (urllib.error.HTTPError,urllib.error.URLError,KeyError) as err:
    print("Owner-only traffic unavailable; retaining prior snapshot.",file=sys.stderr)
else:
    for label,value in zip(("Git Clones (14 days)","Unique Cloners (14 days)","Repository Views (14 days)"),traffic):
        replace_row(label,value)
    body,n=re.subn(r"(?m)^Traffic last measured:.*$","Traffic last measured: "+now,body)
    assert n==1

updated=prefix+start+body+end+suffix
README.write_text(updated,encoding="utf-8")
print("Source / release ZIP downloads:",zip_count)
print("Total release asset downloads:",total_count)
