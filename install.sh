#!/usr/bin/env bash
# Installs (or updates) the latest App Volume Mixer release into /Applications and opens it.
# Usage: curl -fsSL https://raw.githubusercontent.com/motcodes/app-volume-mixer/master/install.sh | bash
set -euo pipefail

url="https://github.com/motcodes/app-volume-mixer/releases/latest/download/AppVolumeMixer.dmg"
app="/Applications/AppVolumeMixer.app"

if [[ "$(uname)" != Darwin ]]; then
  echo "App Volume Mixer runs on macOS only." >&2
  exit 1
fi
version="$(sw_vers -productVersion)"
if (( ${version%%.*} < 26 )); then
  echo "App Volume Mixer needs macOS 26 or later; this Mac runs macOS $version." >&2
  exit 1
fi

tmp="$(mktemp -d)"
mount=""
cleanup() {
  if [[ -n "$mount" ]]; then hdiutil detach -quiet "$mount" || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT

echo "Downloading App Volume Mixer…"
curl -fL --progress-bar "$url" -o "$tmp/AppVolumeMixer.dmg"
mount="$(hdiutil attach -nobrowse -readonly -mountrandom "$tmp" "$tmp/AppVolumeMixer.dmg" 2>/dev/null \
  | awk -F'\t' '$NF ~ /^\// { m = $NF } END { print m }')"
if [[ -z "$mount" || ! -d "$mount/AppVolumeMixer.app" ]]; then
  echo "Couldn't open the downloaded disk image; nothing was changed." >&2
  exit 1
fi

# Quitting an older copy first is safe: every app goes back to its normal volume.
pkill -x AppVolumeMixer 2>/dev/null || true
rm -rf "$app"
ditto "$mount/AppVolumeMixer.app" "$app"
# The app isn't notarized; clear the download flag so Gatekeeper doesn't block the first launch.
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true

echo "Installed $app"
open "$app"
