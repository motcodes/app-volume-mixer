#!/usr/bin/env bash
# Builds build/AppVolumeMixer.app (universal: Apple silicon + Intel).
# Flags: --install (copy to /Applications), --run (open it), --dmg (also write dist/AppVolumeMixer.dmg).
set -euo pipefail
cd "$(dirname "$0")"

install=0
run=0
dmg=0
for arg in "$@"; do
  case "$arg" in
    --install) install=1 ;;
    --run) run=1 ;;
    --dmg) dmg=1 ;;
    *) echo "unknown flag: $arg" >&2; exit 2 ;;
  esac
done

arches=(--arch arm64 --arch x86_64)
swift build -c release --product AppVolumeMixer "${arches[@]}"
bin_path="$(swift build -c release "${arches[@]}" --show-bin-path)"

app="build/AppVolumeMixer.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin_path/AppVolumeMixer" "$app/Contents/MacOS/AppVolumeMixer"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
ditto "$bin_path/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"

# Sign inside-out: Sparkle's helpers, the framework, then the app. Use $CODESIGN_IDENTITY, else the
# self-signed "App Volume Mixer Signing" identity (Scripts/make-signing-cert.sh), else ad-hoc. A stable
# identity keeps the audio permission across updates.
identity="${CODESIGN_IDENTITY:-$(security find-certificate -c "App Volume Mixer Signing" -Z 2>/dev/null | awk '/SHA-1/ { print $3 }')}"
identity="${identity:--}"
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force --sign "$identity" "$sparkle/XPCServices/Installer.xpc"
codesign --force --sign "$identity" --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
codesign --force --sign "$identity" "$sparkle/Autoupdate"
codesign --force --sign "$identity" "$sparkle/Updater.app"
codesign --force --sign "$identity" "$app/Contents/Frameworks/Sparkle.framework"
codesign --force --sign "$identity" \
  --identifier com.matt.AppVolumeMixer \
  --entitlements Resources/AppVolumeMixer.entitlements \
  "$app"

target="$app"
if [[ $install == 1 ]]; then
  rm -rf /Applications/AppVolumeMixer.app
  cp -R "$app" /Applications/AppVolumeMixer.app
  target="/Applications/AppVolumeMixer.app"
fi

if [[ $dmg == 1 ]]; then
  version="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
  out="dist/AppVolumeMixer.dmg"
  staging="$(mktemp -d)"
  trap 'rm -rf "$staging"' EXIT
  # Drag-to-install layout: the app next to a link to /Applications.
  cp -R "$app" "$staging/"
  ln -s /Applications "$staging/Applications"
  mkdir -p dist
  rm -f "$out"
  hdiutil create -quiet -volname "App Volume Mixer $version" -srcfolder "$staging" -fs HFS+ -format UDZO "$out"
  echo "Packaged $out"
fi

echo "Built $target"
if [[ $run == 1 ]]; then
  open "$target"
fi
