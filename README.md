# Lumen

Lumen turns any local video into a **live Desktop and Lock Screen wallpaper** on macOS.

It uses the same path as Apple’s Aerial live wallpapers: your clip is installed into the Aerial catalog and linked for Desktop + Lock. A small Background Items agent only **repairs** that catalog if macOS rewrites it — it does **not** run a second video decoder, so battery use stays in line with stock Aerials.

**Version:** 1.0.0 · **Bundle ID:** `com.aniketdutta.Lumen`

---

## What it does

| Step | What happens |
|------|----------------|
| Choose a video | Inspects `.mov` / `.mp4` / `.m4v` |
| Set as Wallpaper | Encodes a temporal HEVC Aerial-compatible clip when needed, installs it into the Aerial catalog, sets Linked wallpaper for Desktop + Lock |
| While unlocked / locked | macOS `WallpaperAerialsExtension` plays the video (one system decoder) |
| Background agent | Lightweight LaunchAgent repairs catalog/index drift; clears leftover overlay windows from older builds |
| Restore | Puts back your previous wallpaper settings and removes the agent |

**Shortcuts:** ⌘O choose video · Return set wallpaper · ⇧⌘R restore

---

## Prerequisites

- **Mac** with Apple silicon (`arm64`)
- **macOS 26** or later (`LSMinimumSystemVersion`)
- **Command Line Tools** or **Xcode** (for building from source)
  ```bash
  xcode-select --install
  ```
- At least one **Aerial** downloaded once in **System Settings → Wallpaper** (creates the Aerial catalog Lumen writes into)
- Permission to install into `/Applications` and a **Login Items → Background Items** agent (`com.aniketdutta.Lumen.repair`)

Optional: an Apple Development signing identity in Keychain (scripts fall back to ad-hoc `-` if none is found).

---

## Install (from source)

```bash
git clone <your-repo-url> lumen
cd lumen
chmod +x scripts/*.sh
./scripts/install.sh
```

That will:

1. Build `build/Lumen.app` (Xcode if present, otherwise the Swift driver)
2. Install to `/Applications/Lumen.app`
3. Remove older **VideoLock** / **LoopLock** apps and agents
4. Register the Background Items repair agent
5. Clear quarantine flags so the app opens cleanly

Open it:

```bash
open /Applications/Lumen.app
```

### First-run checklist

1. Open **System Settings → Wallpaper** and download any Aerial if you never have.
2. Open Lumen → drop a video → **Set as Wallpaper**.
3. Lock the Mac once to confirm Lock Screen motion.
4. If macOS prompts for Background Items, allow **Lumen**.

---

## Package (distribution)

Build a signed app plus versioned **ZIP** and **DMG** under `dist/`:

```bash
chmod +x scripts/*.sh
./scripts/package.sh
```

Outputs (example):

```
dist/Lumen.app
dist/Lumen-1.0.0.zip
dist/Lumen-1.0.0.dmg
```

Install from a package without rebuilding:

```bash
./scripts/install.sh --from-dist
```

Or drag `Lumen.app` from the DMG into **Applications**, then open the app once and set a wallpaper (the app installs/refreshes its repair agent on apply).

---

## Uninstall

```bash
./scripts/uninstall.sh
```

Removes `/Applications/Lumen.app`, the LaunchAgent, and optional Lumen support files. Use **Restore Previous Wallpaper** in the app first if you want your old Desktop/Lock settings back.

---

## Build only

```bash
./scripts/build.sh
```

Produces `build/Lumen.app` without installing.

Open the Xcode project for IDE builds:

```bash
open VideoLock.xcodeproj
```

(Scheme/product name is still `VideoLock` / `Lumen`.)

---

## How it works (short)

```
Your video → temporal HEVC encode (when needed)
          → Aerial catalog + Linked Index.plist
          → WallpaperAgent / WallpaperAerialsExtension (Desktop + Lock)
Lumen --agent → repair catalog/index only (Background ProcessType)
```

Support files live under:

`~/Library/Application Support/Lumen/`

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| “Download any Aerial…” | System Settings → Wallpaper → download one Aerial, retry |
| Desktop/Lock stuck on still | Re-apply in Lumen; ensure Background Items allow Lumen |
| App won’t open (quarantine) | `xattr -dr com.apple.quarantine /Applications/Lumen.app` |
| Want stock wallpaper back | Lumen → **Restore Previous**, or `./scripts/uninstall.sh` after restore |

---

## Project layout

```
VideoLock/          App sources (SwiftUI + services)
VideoLock.xcodeproj Xcode project
scripts/            build.sh · install.sh · package.sh · uninstall.sh
dist/               Packaged ZIP/DMG (generated, gitignored)
build/              Local build output (gitignored)
```