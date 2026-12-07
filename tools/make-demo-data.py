#!/usr/bin/env python3
"""Generates docs/demo-data.json: a made-up Mac (user "alex") for the website's live demo."""
import json, random, os

random.seed(7)
GB, MB = 1024 ** 3, 1024 ** 2
PRE = "/System/Volumes/Data"
H = "/Users/alex"

# (path, size of files directly in it). Folder totals are summed automatically.
leaves = {}
def add(path, size):
    leaves[path] = leaves.get(path, 0) + int(size)

def spread(base, names, total, depth=2):
    weights = [random.random() ** 2 + 0.05 for _ in names]
    s = sum(weights)
    for n, w in zip(names, weights):
        part = total * w / s
        if depth > 0 and part > 300 * MB:
            spread(f"{base}/{n}", [f"{n[:3]}-{i}" for i in range(random.randint(2, 6))], part, depth - 1)
        else:
            add(f"{base}/{n}", part)

# system & apps
spread("/System/Library", ["Frameworks", "PrivateFrameworks", "AssetsV2", "Caches", "Speech", "Fonts"], 32 * GB)
spread("/Applications", ["Xcode.app", "Docker.app", "Adobe Photoshop 2026", "Microsoft Word.app", "Slack.app", "Visual Studio Code.app", "Spotify.app", "Figma.app", "Google Chrome.app", "Zoom.app"], 46 * GB, 1)
spread("/Library", ["Application Support", "Developer", "Frameworks", "Fonts", "Audio"], 14 * GB)
spread("/opt/homebrew", ["Cellar", "lib", "share", "var"], 9 * GB)
spread("/private/var", ["folders", "db", "vm", "log"], 8 * GB)
# home: user data
spread(f"{H}/Pictures", ["Photos Library.photoslibrary", "Screenshots", "Exports"], 61 * GB, 1)
spread(f"{H}/Movies", ["Final Cut Projects", "Screen Recordings", "Family"], 38 * GB)
spread(f"{H}/Documents", ["Work", "Taxes", "Books", "Scans", "Notes"], 12 * GB)
spread(f"{H}/Downloads", ["Installers", "Archive", "Videos", "PDFs"], 22 * GB)
spread(f"{H}/Music", ["Music", "GarageBand", "Logic"], 9 * GB)
# home: dev stuff
for proj, size in [("web-shop", 4.2), ("mobile-app", 6.5), ("api-server", 2.1), ("landing-page", 1.2), ("ml-experiments", 3.4), ("dotfiles", 0.05)]:
    base = f"{H}/Projects/{proj}"
    add(f"{base}/src", size * 0.12 * GB)
    add(f"{base}/node_modules", size * 0.55 * GB)
    add(f"{base}/.git", size * 0.08 * GB)
    if proj == "mobile-app":
        add(f"{base}/ios/Pods", 1.4 * GB)
        add(f"{base}/android/build", 0.9 * GB)
    if proj == "ml-experiments":
        add(f"{base}/.venv", 2.2 * GB)
    for w in range(random.randint(0, 3)):
        wt = f"{base}/.claude/worktrees/feature-{w}"
        add(f"{wt}/src", size * 0.1 * GB)
        add(f"{wt}/node_modules", size * 0.5 * GB)
spread(f"{H}/Library/Caches", ["com.google.Chrome", "com.spotify.client", "Adobe", "JetBrains", "ms-playwright", "Homebrew", "pip"], 24 * GB, 1)
spread(f"{H}/Library/Application Support", ["Slack", "Code", "Google", "Spotify", "Steam", "Figma"], 18 * GB, 1)
add(f"{H}/Library/Logs", 1.3 * GB)
add(f"{H}/Library/Containers/com.docker.docker/Data/vms", 41 * GB)
add(f"{H}/Library/Developer/Xcode/DerivedData", 14 * GB)
add(f"{H}/Library/Developer/Xcode/iOS DeviceSupport", 6 * GB)
add(f"{H}/Library/Developer/CoreSimulator/Devices", 19 * GB)
add(f"{H}/Library/Android/sdk", 11 * GB)
add(f"{H}/.cache/huggingface/hub", 27 * GB)
add(f"{H}/.ollama/models", 15 * GB)
add(f"{H}/.npm/_cacache", 5.5 * GB)
add(f"{H}/.gradle/caches", 6.1 * GB)
add(f"{H}/.Trash", 3.7 * GB)

# roll up into folder totals
totals = {}
for p, s in leaves.items():
    while True:
        totals[p] = totals.get(p, 0) + s
        if p == "/":
            break
        p = os.path.dirname(p) or "/"
entries = [[PRE + (p if p != "/" else ""), s] for p, s in totals.items() if s >= 10 * MB]
entries.sort(key=lambda e: len(e[0]), reverse=True)

cap = 994_662_584_320
used = totals["/"] + 60 * GB
data = {"root": PRE, "whole": True, "entries": entries, "folders": 812_440, "files": 3_904_118,
        "unreadable": 0, "seconds": 142, "disk": {"name": "Macintosh HD", "cap": cap, "free": cap - used},
        "fda": True, "user": "alex", "home": H, "scanned": "2026-12-07T09:00:00Z", "minMB": 10}
out = os.path.join(os.path.dirname(__file__), "..", "docs", "demo-data.json")
with open(out, "w") as f:
    json.dump(data, f, separators=(",", ":"))
print(len(entries), "folders,", round(totals["/"] / GB), "GB")
