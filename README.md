<p align="center"><img src="docs/icon.png" width="96" alt=""></p>
<h1 align="center">Disk Map</h1>
<p align="center">See where your Mac's disk space goes. A free, open-source, read-only treemap disk analyzer for macOS, in the spirit of WinDirStat.</p>
<p align="center">
  <a href="https://github.com/mitch1991/diskmap/releases/latest/download/DiskMap.dmg"><b>Download for Mac</b></a> ·
  <a href="https://mitch1991.github.io/diskmap/demo.html">Live demo</a> ·
  <a href="https://mitch1991.github.io/diskmap/">Website</a>
</p>

## Features

- **Treemap + folder tree.** Every folder is drawn as a block sized by the space it uses. The tree and the treemap stay in sync.
- **Go to folder.** Click any block (or right-click a tree row) to open that folder in Finder, show it in Finder, zoom in or out, or copy its path.
- **What you can reclaim.** Finds caches, `node_modules`, Xcode DerivedData, Docker images, simulators, local AI models, Claude Code worktrees, other accounts and more. Each is labelled *safe* (rebuilds by itself) or *review*, with the biggest folders and how to clear them.
- **History.** Every scan is remembered, so you can see which folders grew since last time and how free space changes over time.
- **Export.** Save a scan as one self-contained HTML report that opens in any browser.
- **Read-only and private.** Disk Map never deletes, moves or uploads anything.
- Native and small. Runs on Apple silicon and Intel, macOS 12+, with light and dark mode.

## Install

1. Download [**DiskMap.dmg**](https://github.com/mitch1991/diskmap/releases/latest/download/DiskMap.dmg), open it and drag **Disk Map** into **Applications**.
2. Open it like any app. Releases are signed with a Developer ID and notarized by Apple.
3. **Full Disk Access.** On first launch Disk Map shows how to grant it. macOS can't show a pop-up for this permission, so the app opens the right Settings pane for you. Turn on **Disk Map** under System Settings › Privacy & Security › Full Disk Access, then relaunch. Without it, folders macOS protects (Mail, Safari, app containers, other accounts) are left out of the totals.

> **Company Macs:** endpoint-security tools such as CrowdStrike Falcon may quarantine unsigned builds of apps that read the whole disk. Use the notarized release, not a local `./build.sh` build. If it's still blocked, ask IT to allow Developer ID team `7JGUJS87L5`.

## Use

| Action | How |
|---|---|
| Scan everything | **Scan whole Mac** (⌘N) |
| Scan one folder or drive | **Scan a folder…** (⌘O) |
| Open a folder in Finder | Click its block › **Go to folder** |
| Zoom | Double-click a block; use the path bar, **Zoom out** or ⌫ to go back |
| Rescan / export | **Rescan** (⌘R) · **Export…** (⌘E) |

Scan history is stored in `~/Library/Application Support/Disk Map/history.json`.

## Build from source

Needs Xcode or the Command Line Tools (Swift 5.9+).

```bash
./build.sh                       # → dist/Disk Map.app and dist/DiskMap-1.0.0.dmg
VERSION=1.2.0 ./build.sh         # custom version
```

The project is deliberately simple: no Xcode project and no dependencies.

```
Sources/main.swift       app window, menus, WKWebView bridge, Finder actions, Full Disk Access
Sources/Scanner.swift    fts-based scanner (like `du -x`: one volume, hard links counted once)
Tests/main.swift         scanner check run in CI (compares totals with du, incl. unreadable folders)
Resources/app.html       the whole UI: home, progress, treemap, tree, reclaim, history
docs/                    website (GitHub Pages) + demo data
tools/make-demo-data.py  generates the made-up Mac used by the live demo
```

## Releases

Pushing a tag like `v1.0.1` makes GitHub Actions build the universal app on a macOS runner and publish a release with `DiskMap.dmg`. Pushes to `main` build and check the app (the DMG is attached as a workflow artifact) and redeploy the website.

### Signing & notarization

Release tags are signed with a Developer ID and notarized when these repository secrets exist. `tools/setup-signing.sh` sets them from a certificate and key. Without them, builds are ad-hoc signed.

| Secret | Value |
|---|---|
| `MACOS_CERT_P12` | Developer ID Application certificate exported as .p12, base64-encoded |
| `MACOS_CERT_PASSWORD` | the .p12 password |
| `MACOS_SIGN_IDENTITY` | e.g. `Developer ID Application: Your Name (TEAMID)` |
| `NOTARY_APPLE_ID` / `NOTARY_PASSWORD` / `NOTARY_TEAM_ID` | Apple ID, app-specific password, team ID |

## License

[MIT](LICENSE)
