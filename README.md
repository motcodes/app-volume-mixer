<p align="center"><img src="docs/icon.png" width="96" alt="App Volume Mixer icon"></p>

<h1 align="center">App Volume Mixer</h1>

<p align="center">Per-app volume control for the macOS menu bar.<br>Turn Spotify down without touching your call, mute one browser, keep everything else as it is.</p>

<p align="center">
  <img src="docs/screenshots/mixer.png" width="340" alt="The mixer panel: an All Apps slider and one slider per app">
  <img src="docs/screenshots/output.png" width="340" alt="The mixer panel with the output device list open">
</p>

## Features

- **A slider and mute for every app** that plays sound, plus an **All Apps** slider on top.
- **Remembers each app's volume** and reapplies it whenever the app plays again.
- **Always Show list**: keep apps like Spotify, Music, or your browsers in the mixer even while they're silent.
- **Output picker**: switch between speakers, headphones and displays; the mix follows the new device.
- Control Center–style Liquid Glass design, launch at login, and a volume-knob menu bar icon that shows the All Apps level.
- **Automatic updates** via [Sparkle](https://sparkle-project.org).
- No drivers, kernel extensions or virtual audio devices.

## Requirements

- macOS 26 (Tahoe) or later, on an Apple silicon or Intel Mac.

## Install

### One-line install (recommended)

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/motcodes/app-volume-mixer/master/install.sh | bash
```

It downloads the latest release, copies `AppVolumeMixer.app` into `/Applications`, and opens it. Run it again any time to update. You can [read the script](install.sh) before running it.

### Download the app

1. Download **[AppVolumeMixer.dmg](https://github.com/motcodes/app-volume-mixer/releases/latest/download/AppVolumeMixer.dmg)** from the [latest release](https://github.com/motcodes/app-volume-mixer/releases/latest).
2. Open the DMG and drag **App Volume Mixer** onto **Applications**.
3. Open it from Applications. macOS will block the first launch because the app isn't notarized by Apple (see [below](#why-does-macos-say-the-app-cant-be-opened)). Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**.

### Build from source

Requires Xcode 26 or later.

```sh
git clone https://github.com/motcodes/app-volume-mixer.git
cd app-volume-mixer
./build.sh --install --run
```

`build.sh` builds a universal app into `build/`. Flags: `--install` copies it to `/Applications`, `--run` opens it, `--dmg` also writes `dist/AppVolumeMixer.dmg`.

## Updates

App Volume Mixer keeps itself up to date. It checks for a new version once a day, downloads it in the background, and installs it the next time the app quits or restarts. Updates are signed, and the app checks the signature before installing.

- **Settings › Updates** has **Check for Updates…** and switches to turn automatic checking and installing on or off.
- **Version 0.1.0 can't update itself.** If you installed 0.1.0, run the one-line install command once more; later versions update automatically.
- You can always update by hand by running the one-line install command again.

### Publishing a release (maintainers)

```sh
./release.sh 0.3.0 "What changed in this version."
```

This raises the version and build number, builds the DMG, creates the GitHub release, signs the DMG with the Sparkle key from the login keychain (account `app-volume-mixer`), and pushes the updated `appcast.xml` that installed copies read. If a run fails after the release was created, run the same command again: it only redoes the appcast step.

Two keys live in the maintainer's login keychain. Back up both:

- **Sparkle update key** (`generate_keys --account app-volume-mixer -x key.txt`). Without it, installed copies can't verify new updates.
- **"App Volume Mixer Signing" certificate**, created once with `Scripts/make-signing-cert.sh` (export it from Keychain Access as a .p12). `build.sh` signs with it so macOS keeps the audio permission across updates. A new certificate means every user is asked for permission once more.

## First launch

1. Click the knob icon in the menu bar.
2. Click **Allow Access…** and approve the **audio recording** prompt. App Volume Mixer needs this to adjust other apps' audio. It never records or saves anything; the audio is played straight back at the volume you set.
3. Play something. Each app that makes sound gets its own row.

If you denied the prompt, turn App Volume Mixer on under **System Settings › Privacy & Security › Screen & System Audio Recording**, then relaunch it.

<p align="center"><img src="docs/screenshots/settings.png" width="420" alt="Settings: Launch at Login and the Always Show list with a slider per app"></p>

## Using it

- **Volume and mute:** drag an app's slider, or click the speaker on its left to mute it. Settings are saved per app.
- **Output:** click the round AirPlay button next to the All Apps slider to pick an output device. AirPlay receivers (Apple TV, HomePod, other Macs) can only be chosen by macOS itself, so **AirPlay Devices…** opens the Sound settings; once picked, the receiver shows up in the list.
- **Settings** (gear button, or ⌘, while the panel is open): turn on **Launch at Login**, and manage the **Always Show** list. Add apps from the ones that are open or from your Applications folder, switch them on or off, remove them, and set their volume even while they're closed.
- **Quit** restores every app to its normal volume immediately.

## How it works

App Volume Mixer uses Core Audio [process taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) (macOS 14.2+). For each app it captures that app's audio, mutes the original while it's being captured, and plays it back at your volume through a private aggregate device on your current output. If App Volume Mixer quits or crashes, macOS unmutes the apps on its own. System sounds, notifications and background services are never touched.

## FAQ

### Why does macOS say the app can't be opened?

Releases are signed locally, not with a paid Apple Developer ID, so they aren't notarized. Allow it once under **System Settings › Privacy & Security › Open Anyway**, or run:

```sh
xattr -dr com.apple.quarantine /Applications/AppVolumeMixer.app
```

The one-line installer does this for you.

### It asks for audio access again after an update

From 0.2.1 on, releases are signed with the same certificate, so macOS keeps the permission across updates. Updating from 0.2.0 or earlier asks once more. If it ever keeps asking, reset it with `tccutil reset AudioCapture com.matt.AppVolumeMixer` and approve the prompt again.

### Why aren't my AirPlay speakers in the list?

macOS doesn't let apps list or switch to AirPlay receivers. Use **AirPlay Devices…** at the bottom of the output list; after you choose one there, it appears in the list and the mix moves to it.

## Uninstall

1. Click **Quit** in the panel.
2. Delete `/Applications/AppVolumeMixer.app`.
3. Optionally remove its settings and permission:

   ```sh
   defaults delete com.matt.AppVolumeMixer
   tccutil reset AudioCapture com.matt.AppVolumeMixer
   ```
