#!/usr/bin/env bash
# Builds build/AppVolumeMixer.app. Flags: --install (copy to /Applications), --run (open it).
set -euo pipefail
cd "$(dirname "$0")"

install=0
run=0
for arg in "$@"; do
  case "$arg" in
    --install) install=1 ;;
    --run) run=1 ;;
    *) echo "unknown flag: $arg" >&2; exit 2 ;;
  esac
done

swift build -c release --product AppVolumeMixer
bin_path="$(swift build -c release --show-bin-path)"

app="build/AppVolumeMixer.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_path/AppVolumeMixer" "$app/Contents/MacOS/AppVolumeMixer"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign "${CODESIGN_IDENTITY:--}" \
  --identifier com.matt.AppVolumeMixer \
  --entitlements Resources/AppVolumeMixer.entitlements \
  "$app"

target="$app"
if [[ $install == 1 ]]; then
  rm -rf /Applications/AppVolumeMixer.app
  cp -R "$app" /Applications/AppVolumeMixer.app
  target="/Applications/AppVolumeMixer.app"
fi

echo "Built $target"
if [[ $run == 1 ]]; then
  open "$target"
fi
