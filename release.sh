#!/usr/bin/env bash
# Publishes a new version that installed copies pick up through Sparkle auto-updates.
#   ./release.sh 0.3.0 "What changed in this version."
# New version: bump the version and build number, build and package the DMG, create the GitHub release,
# then sign the DMG for Sparkle and push the updated appcast.xml (only once the download exists).
# Existing version (e.g. a run that failed after creating the release): only the appcast step runs,
# using the DMG attached to that release. Safe to rerun.
# Needs: the gh CLI, the Sparkle key in the login keychain (account "app-volume-mixer", from
# generate_keys), and ideally the "App Volume Mixer Signing" identity (Scripts/make-signing-cert.sh).
set -euo pipefail
cd "$(dirname "$0")"

version="${1:-}"
notes="${2:-}"
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: ./release.sh X.Y.Z \"release notes\"" >&2
  exit 2
fi

repo="motcodes/app-volume-mixer"
tag="v$version"
plist="Resources/Info.plist"
sparkle_bin=".build/artifacts/sparkle/Sparkle/bin"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  echo "Release $tag already exists; updating the appcast from its DMG."
  gh release download "$tag" --repo "$repo" --pattern AppVolumeMixer.dmg --dir "$stage"
  [[ -n "$notes" ]] || notes="$(gh release view "$tag" --repo "$repo" --json body --jq .body)"
else
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "Commit or stash your changes first." >&2
    exit 1
  fi
  if ! security find-certificate -c "App Volume Mixer Signing" >/dev/null 2>&1; then
    echo "Warning: no \"App Volume Mixer Signing\" identity; this release will be ad-hoc signed and" \
      "users will be asked for audio access again. Run Scripts/make-signing-cert.sh to fix." >&2
  fi

  # Sparkle compares CFBundleVersion, so every release needs a higher build number.
  build=$(( $(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$plist") + 1 ))
  /usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $version" "$plist"
  /usr/libexec/PlistBuddy -c "Set CFBundleVersion $build" "$plist"
  # Until the bump is committed, a failure puts Info.plist back so the script can simply be rerun.
  trap 'git checkout -- "$plist"; rm -rf "$stage"' EXIT
  ./build.sh --dmg
  git commit -q -m "Release $version" -- "$plist"
  trap 'rm -rf "$stage"' EXIT

  git push -q origin HEAD
  gh release create "$tag" dist/AppVolumeMixer.dmg --repo "$repo" --target "$(git rev-parse HEAD)" \
    --title "App Volume Mixer $version" --notes "${notes:-App Volume Mixer $version}"
  cp dist/AppVolumeMixer.dmg "$stage/"
fi

# Sign the DMG and point the appcast at this release's download.
if [[ -n "$notes" ]]; then
  printf '<p>%s</p>\n' "$(printf '%s' "$notes" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')" > "$stage/AppVolumeMixer.html"
fi
"$sparkle_bin/generate_appcast" --account app-volume-mixer --embed-release-notes \
  --download-url-prefix "https://github.com/$repo/releases/download/$tag/" -o appcast.xml "$stage"

if ! git diff --quiet -- appcast.xml; then
  git commit -q -m "Update appcast for $version" -- appcast.xml
  git push -q origin HEAD
fi
echo "Released $version: https://github.com/$repo/releases/tag/$tag"
