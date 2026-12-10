#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns from the knob artwork in Sources/AppVolumeMixer/VolumeKnobGlyph.swift.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -O Sources/AppVolumeMixer/VolumeKnobGlyph.swift Scripts/make-icon/main.swift -o "$tmp/make-icon"
"$tmp/make-icon" "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
