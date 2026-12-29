#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# ./build.sh installs a local build in /Applications. ./build.sh --release signs with
# Developer ID, notarizes and staples, and leaves the app and its disk image in build/ (#5).
# ./build.sh --dev is for trying a change: a debug build, which compiles three to five
# times faster, then it quits the running app, installs the new one and returns when its window is
# up. Judge the speed of boards on a build without it.
RELEASE=false
DEV=false
CONFIG=release
# A mistyped flag stops here instead of installing.
case "$*" in
  "") ;;
  --release) RELEASE=true ;;
  --dev) DEV=true; CONFIG=debug ;;
  *) echo "usage: ./build.sh [--dev | --release]" >&2; exit 2 ;;
esac
RELEASE_IDENTITY="${LIKEIT_RELEASE_IDENTITY:-Developer ID Application: BANG & CO. ApS (8CBRAVVAAQ)}"
NOTARY_PROFILE="${LIKEIT_NOTARY_PROFILE:-likeit-notary}"

swift build -c "$CONFIG"

APP=build/likeit.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/likeit" "$APP/Contents/MacOS/"
cp -R ".build/$CONFIG/likeit_likeit.bundle" "$APP/Contents/Resources/"

# The agent skills the app installs in ~/.claude/skills (AgentTools.swift). The stamp
# tells it a build brings new ones.
STAMP=$(date +%s)
for SKILL in likeit-canvas likeit-setup likeit-docs likeit-watch; do
  mkdir -p "$APP/Contents/Resources/skills"
  cp -R "skills/$SKILL" "$APP/Contents/Resources/skills/"
  echo "$STAMP" > "$APP/Contents/Resources/skills/$SKILL/.likeit-version"
done
# The example board Home opens (AppModel.openExample), without its snapshots and notes.
rsync -a --exclude .design examples/landing/likeit/ "$APP/Contents/Resources/example/"
# SwiftPM copies Templates as it is on disk, git-ignored files too: notes made by opening
# the template in likeit would go into every new project.
find "$APP/Contents/Resources/likeit_likeit.bundle" -name .design -prune -exec rm -rf {} +
cp Info.plist "$APP/Contents/Info.plist"
# The clone this app is built from, so it can update itself there (UpdateChecker). A
# release build goes to other people's Macs, where that path means nothing.
if ! $RELEASE && git rev-parse --git-dir >/dev/null 2>&1; then
  plutil -insert LikeitSourceRepository -string "$PWD" "$APP/Contents/Info.plist"
fi
cp AppIcon.icns AppIconDark.png "$APP/Contents/Resources/"
# likeit's own license and those of the packages in its web bundles (editor/build.mjs).
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"

if $RELEASE; then
  # Sends a file to Apple's notary service and waits for the verdict.
  notarize() {
    local OUT ID
    echo "Notarizing $1 (usually a few minutes)…"
    OUT=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1) || true
    echo "$OUT"
    if ! grep -q "status: Accepted" <<<"$OUT"; then
      ID=$(awk '/^  id: /{print $2; exit}' <<<"$OUT")
      [[ -n "$ID" ]] && xcrun notarytool log "$ID" --keychain-profile "$NOTARY_PROFILE"
      echo "❌ Notarization failed" >&2
      exit 1
    fi
  }

  # Hardened runtime and a secure timestamp, which notarization requires. The bundle's
  # only Mach-O is the executable; the CLI in Templates/bin is a script and is sealed
  # by the app's signature.
  codesign --force --options runtime --timestamp --entitlements likeit.entitlements \
    --sign "$RELEASE_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"

  ZIP=build/likeit-notarize.zip
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  notarize "$ZIP"
  rm -f "$ZIP"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose=4 "$APP"

  # The download (#5): a disk image with the stapled app, a link to /Applications and
  # dmg/background.tiff behind them. Finder lays the window out on a writable image,
  # which is then compressed, signed, notarized and stapled like the app.
  VERSION=$(plutil -extract CFBundleShortVersionString raw Info.plist)
  DMG=build/likeit-$VERSION.dmg
  RW=build/likeit-rw.dmg
  STAGE=$(mktemp -d)
  ditto "$APP" "$STAGE/likeit.app"
  ln -s /Applications "$STAGE/Applications"
  mkdir "$STAGE/.background"
  cp dmg/background.tiff "$STAGE/.background/"
  rm -f "$DMG" "$RW"
  hdiutil create -quiet -volname likeit -srcfolder "$STAGE" -fs HFS+ -format UDRW "$RW"
  rm -rf "$STAGE"
  MOUNT=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | awk -F'\t' '/\/Volumes\//{print $NF}')
  osascript <<EOF
tell application "Finder"
  tell disk "$(basename "$MOUNT")"
    open
    tell container window
      set current view to icon view
      set toolbar visible to false
      set statusbar visible to false
      set bounds to {200, 200, 860, 600}
    end tell
    set opts to icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "likeit.app" to {170, 190}
    set position of item "Applications" to {490, 190}
    update without registering applications
    delay 2
    close
  end tell
end tell
EOF
  sync
  hdiutil detach -quiet "$MOUNT"
  hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
  rm -f "$RW"
  codesign --timestamp --sign "$RELEASE_IDENTITY" "$DMG"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG"
  echo "✅ Notarized $PWD/$APP and $PWD/$DMG"
  exit 0
fi

# A fixed identity keeps the app the same app to macOS across builds, so its privacy
# permissions (Desktop, Automation) stick. Ad hoc signing ties them to each build's hash.
# Make it once: a self-signed code signing certificate named "likeit Local Signing" in
# the login keychain. Without it the build falls back to ad hoc.
IDENTITY="likeit Local Signing"
security find-identity -p codesigning | grep -q "\"$IDENTITY\"" || IDENTITY=-
codesign --force --deep --sign "$IDENTITY" "$APP"

RUNNING=/Applications/likeit.app/Contents/MacOS/likeit
if $DEV && pgrep -qf "^$RUNNING"; then
  # A normal quit, so the app saves and can ask about drafts. Cancelled, nothing is replaced.
  if ! osascript -e 'tell application id "com.mathiasbang.likeit" to quit' >/dev/null; then
    echo "❌ likeit didn't quit, so the new build is not installed" >&2
    exit 1
  fi
  DEADLINE=$((SECONDS + 10))
  while pgrep -qf "^$RUNNING"; do
    if ((SECONDS >= DEADLINE)); then
      echo "❌ likeit is still running, so the new build is not installed" >&2
      exit 1
    fi
    sleep 0.1
  done
fi

rm -rf /Applications/likeit.app
mv "$APP" /Applications/

# Refresh LaunchServices so Finder picks up the document types. The build copy is moved,
# not copied: macOS registers a bundle left in build/ again seconds after -u, and Open
# With then lists likeit twice.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f /Applications/likeit.app
"$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true

echo "✅ Installed /Applications/likeit.app"

if $DEV; then
  open /Applications/likeit.app
  # Up means a normal window on screen; a board in it may still be loading its frames.
  DEADLINE=$((SECONDS + 15))
  while ((SECONDS < DEADLINE)); do
    PID=$(pgrep -nf "^$RUNNING" || true)
    if [[ -n "$PID" ]] && osascript -l JavaScript - "$PID" <<'EOF' | grep -q true
ObjC.import('CoreGraphics')
function run([pid]) {
  const windows = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)))
  return windows.some((w) => w.kCGWindowOwnerPID === Number(pid) && w.kCGWindowLayer === 0)
}
EOF
    then
      echo "✅ Running, process $PID"
      exit 0
    fi
    sleep 0.1
  done
  echo "❌ likeit was opened but shows no window after 15 s" >&2
  exit 1
fi
