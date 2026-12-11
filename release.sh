#!/usr/bin/env bash
# Publishes a new version that installed copies pick up through Sparkle auto-updates.
#   ./release.sh 0.2.0 "What changed in this version."
# Steps: bump the version and build number, build and package the DMG, create the GitHub release with it,
# then sign it for Sparkle and push the updated appcast.xml (only after the download exists).
# Needs: a clean git tree on master, the gh CLI, and the Sparkle signing key in the login keychain
# (account "app-volume-mixer", created with generate_keys).
set -euo pipefail
cd "$(dirname "$0")"

version="${1:-}"
notes="${2:-}"
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: ./release.sh X.Y.Z \"release notes\"" >&2
  exit 2
fi
if [[ -n "$(git status --porcelain)" ]]; then
  echo "Commit or stash your changes first." >&2
  exit 1
fi

repo="motcodes/app-volume-mixer"
tag="v$version"
plist="Resources/Info.plist"
sparkle_bin=".build/artifacts/sparkle/Sparkle/bin"

# Sparkle compares CFBundleVersion, so every release needs a higher build number.
build=$(( $(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$plist") + 1 ))
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $version" "$plist"
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $build" "$plist"

./build.sh --dmg

git commit -q -m "Release $version" -- "$plist"
git push -q origin HEAD
gh release create "$tag" dist/AppVolumeMixer.dmg --repo "$repo" --target "$(git rev-parse HEAD)" \
  --title "App Volume Mixer $version" --notes "${notes:-App Volume Mixer $version}"

# Sign the DMG and point the appcast at this release's download.
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp dist/AppVolumeMixer.dmg "$stage/"
if [[ -n "$notes" ]]; then
  printf '<p>%s</p>\n' "$(printf '%s' "$notes" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')" > "$stage/AppVolumeMixer.html"
fi
"$sparkle_bin/generate_appcast" --account app-volume-mixer --embed-release-notes \
  --download-url-prefix "https://github.com/$repo/releases/download/$tag/" -o appcast.xml "$stage"

git add appcast.xml
git commit -q -m "Update appcast for $version"
git push -q origin HEAD
echo "Released $version (build $build): https://github.com/$repo/releases/tag/$tag"
