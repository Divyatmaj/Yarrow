<img src="assets/yarrow-logo.png" width="104" alt="Yarrow logo: a pixel cat with one big eye">

# Yarrow

*Formerly Mac Buddy.*

A native macOS app that keeps your Mac tidy **and tells you why it misbehaves**. It suggests what's safe to delete, finds space hogs and duplicates, uninstalls apps cleanly, and watches quietly from the menu bar. When the Mac gets hot, freezes or slows down, Yarrow records the cause in plain English.

It's built to be the opposite of a resource hog. Measured on an M4 MacBook Pro, the monitor uses about **0.3% CPU and 12 MB of memory**. Scans run on the low-power efficiency cores with throttled disk access.

## Features

| | |
|---|---|
| **Overview** | Disk usage, live health and recommendations. For example, it warns about code projects syncing to iCloud and a bloated Docker disk image. |
| **Smart Cleanup** | App caches, Xcode build data, developer package caches (npm, pnpm, Yarn, pip, uv, Homebrew, CocoaPods, Gradle, Cargo, Go, Bun, Electron, React Native), `node_modules` in projects idle for 30+ days, old logs, old installers, Mail downloads, device backups and the Trash. Every item is labelled *Safe* or *Review*. Caches of running apps and of macOS itself are never touched. |
| **Space Explorer** | Drill into any folder, sorted by size, with a chart. |
| **Large & Old Files** | Big files with the date they were last used, filtered by size and age. |
| **Duplicates** | Finds byte-identical files in three stages: same size, then a hash of the first and last 64 KB, then a full SHA-256 hash. It never deletes every copy, and it prefers to keep the original rather than the copy in Downloads. Hard links are ignored. |
| **Apps** | Size and last-opened date for every app, plus an uninstaller that also finds leftovers in `~/Library`. |
| **Startup Items** | Launch agents and daemons, with broken ones (pointing to deleted apps) flagged. Per-user items can be removed in one click. |
| **Health & Heat** | Live CPU, memory, temperature state and the busiest apps, grouped by app (all of Chrome's helpers count as "Google Chrome"). The **Diagnose** button explains what's slowing the Mac down right now. |
| **Activity** | Every running process, grouped by its app. Open an app to see each process with its memory, CPU and disk use, plus how much space the app takes on disk. Sort, search, reload (⌘R), pause, or quit an app from the list. |
| **Hardware** | Battery, SSD wear, fan, temperatures and power. Click a line for its raw value, source and time. Anything that can't be read says "not available". |
| **Incident log + notifications** | Detects overheating, **system freezes** (the monitor's own timer gets starved), sustained heavy load, runaway apps, memory pressure and heavy disk writing. Each incident names the culprits, explains what they do and what to do about them, and cross-checks causes, e.g. "iCloud is syncing while Xcode is open". |
| **Cleanup History** | Everything that was removed, with its size and the reason. |

**Safety:** everything goes to the **Trash** by default, so any mistake can be undone in Finder. Only emptying the Trash itself is permanent, and it is never pre-selected.

## Build & run

Requires macOS 14+ and Xcode Command Line Tools (Swift 6).

```sh
./scripts/build-app.sh            # builds build/Yarrow.app
./scripts/build-app.sh --install  # …and copies it to /Applications
```

For development: `swift run` (notifications need the bundled app).
Headless check of the engines (deletes nothing): `.build/release/MacBuddy --selftest`.

**Tip:** grant Full Disk Access (System Settings › Privacy & Security) so Yarrow can measure protected folders such as Mail.

Tests: `./scripts/test.sh`. In views, use `@ViewState` instead of `@State`, so the app keeps building without full Xcode.

## Terminal command

[`cli/`](cli/README.md) has a small `yarrow` command that lists big files and duplicates. It's an experiment written in Blood, and the app doesn't depend on it.

## Updates

Yarrow checks this repo's releases every few hours. When there's a newer one it sends a notification and shows **Update now** in the sidebar; one click downloads it, swaps the app and reopens it. You can turn the checks off in Settings. Version 0.1.0 doesn't have this, so it has to be replaced by hand once.

To make a release, run `./scripts/release.sh 0.2.0 notes.md`, and add `--publish` to put it on GitHub. Updates are signed with a private key that isn't in this repo, and the app refuses to install anything else. A release without a signature still shows up, but only as a link.

## About the numbers

macOS only gives exact per-process figures for your own processes. For the rest, such as WindowServer, Yarrow asks Apple's `ps` and `top`, so their memory is rounded and their disk use isn't shown. Apple doesn't document the temperature, fan and power sensors. The values are what the sensors report, but which part of the chip each belongs to is worked out from its name.

## Layout

```
Sources/CNVMe/       reads the SSD health log (C)
Sources/YarrowCore/  hardware readings, with their raw values and sources
Sources/MacBuddy/
  App/       app shell, overview, recommendations, menu bar, settings, history, self-test
  Core/      fts-based disk walker, safe file actions, prefs, shared UI components
  Cleanup/   junk rules + Smart Cleanup
  Explorer/  Space Explorer
  Files/     large/old files, duplicates
  Apps/      app list + uninstaller
  Startup/   launch agents/daemons
  Monitor/   sampler, process catalog, incident detection, Health & Heat, Activity and Hardware UI
scripts/     build, release, signing, icon and logo scripts (the logo is drawn in make-logo.swift)
```

Data (incident log, cleanup history) lives in `~/Library/Application Support/Mac Buddy/`.
