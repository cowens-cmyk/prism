#!/bin/bash
# Builds Prism and signs it with Hope Church's Developer ID through Xcode's
# cloud signing, for a Mac where Xcode is signed in to the team but no
# Developer ID certificate is in the Keychain (the booth Mac). Packages a DMG
# in build/dist and, with --publish, pushes main and makes it a GitHub
# release that installed copies update from. Not notarized: the updater
# checks the Developer ID signature (AppUpdater), and its downloads aren't
# quarantined, so Gatekeeper doesn't stop them.
#
#   scripts/release-cloud.sh            # test, build, sign, DMG
#   scripts/release-cloud.sh --publish  # and the GitHub release
#
# Needs xcodegen and gh (signed in) on PATH. RELEASE_WORK sets where it
# builds (default $TMPDIR/prism-release-cloud); keep it off ~/Desktop.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="${PRISM_REPO:-cowens-cmyk/prism}"
TEAM="${DEVELOPER_TEAM:-TCAQTA64TB}"
WORK="${RELEASE_WORK:-${TMPDIR:-/tmp}/prism-release-cloud}"
PUBLISH=0
[ "${1:-}" = "--publish" ] && PUBLISH=1
VERSION="$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' "$ROOT/project.yml")"
BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD)"
echo "==> Prism $VERSION (build $BUILD_NUMBER)"
if [ $PUBLISH = 1 ]; then
  if gh release view "v$VERSION" --repo "$REPO" >/dev/null 2>&1; then
    echo "v$VERSION is already released: bump MARKETING_VERSION in project.yml" >&2
    exit 1
  fi
  if [ -n "$(git -C "$ROOT" status --porcelain)" ]; then
    echo "Uncommitted changes: commit them first" >&2
    exit 1
  fi
fi
rm -rf "$WORK" && mkdir -p "$WORK"

echo "==> Testing LightsCore"
swift test --package-path "$ROOT/Packages/LightsCore" --scratch-path "$WORK/core" > "$WORK/test.log" 2>&1 \
  || { tail -30 "$WORK/test.log"; exit 1; }
tail -1 "$WORK/test.log"

xcodegen generate --spec "$ROOT/project.yml" --project "$ROOT" | tail -1
echo "==> Archiving"
xcodebuild -project "$ROOT/Prism.xcodeproj" -scheme Prism -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$WORK/dd" -archivePath "$WORK/Prism.xcarchive" \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  archive > "$WORK/archive.log" 2>&1 || { tail -20 "$WORK/archive.log"; exit 1; }
ARCHIVED="$WORK/Prism.xcarchive/Products/Applications/Prism.app"
# The export keeps the hardened runtime from the archive's signature.
codesign --force --options runtime --sign - "$ARCHIVED"
cat > "$WORK/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM</string>
<key>destination</key><string>export</string>
</dict></plist>
PLIST
echo "==> Signing with Developer ID (cloud)"
xcodebuild -exportArchive -archivePath "$WORK/Prism.xcarchive" -exportPath "$WORK/export" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" -allowProvisioningUpdates > "$WORK/export.log" 2>&1 \
  || { tail -20 "$WORK/export.log"; exit 1; }
APP="$WORK/export/Prism.app"
codesign --verify --strict --deep "$APP"
# What the updater checks (AppUpdater).
codesign -v -R="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$APP"

echo "==> Building the DMG"
DIST="$ROOT/build/dist"
rm -rf "$DIST" && mkdir -p "$DIST/stage"
ditto "$APP" "$DIST/stage/Prism.app"
ln -s /Applications "$DIST/stage/Applications"
hdiutil create -volname "Prism" -srcfolder "$DIST/stage" -ov -format UDZO "$DIST/Prism-$VERSION.dmg" >/dev/null
rm -rf "$DIST/stage"
echo "==> $DIST/Prism-$VERSION.dmg"

if [ $PUBLISH = 1 ]; then
  echo "==> Publishing v$VERSION to $REPO"
  PREVIOUS="$(gh release view --repo "$REPO" --json tagName -q .tagName 2>/dev/null || true)"
  NOTES="$WORK/notes.md"
  # Releases are tagged on GitHub; fetch them so the notes can start there.
  git -C "$ROOT" fetch --quiet --tags origin || true
  if [ -n "$PREVIOUS" ] && git -C "$ROOT" log "$PREVIOUS..HEAD" --format="- %s" > "$NOTES" 2>/dev/null; then :; else echo "Prism $VERSION" > "$NOTES"; fi
  git -C "$ROOT" push origin HEAD:main
  gh release create "v$VERSION" "$DIST/Prism-$VERSION.dmg" --repo "$REPO" \
    --target "$(git -C "$ROOT" rev-parse HEAD)" --title "Prism $VERSION" --notes-file "$NOTES"
fi
