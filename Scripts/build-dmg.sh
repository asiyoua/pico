#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
die() { echo "$*" >&2; exit 1; }

candidate=0
reuse=0
for arg in "$@"; do
  case "$arg" in
    --candidate) candidate=1 ;;
    --from-app) reuse=1 ;;
    *) die "Usage: zsh Scripts/build-dmg.sh [--candidate] [--from-app]" ;;
  esac
done

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2"; }
VERSION="$(plist CFBundleShortVersionString Resources/Info.plist)"
BUILD="$(plist CFBundleVersion Resources/Info.plist)"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' && "$BUILD" == <-> ]] || die "Invalid version or build"
OUT="$ROOT/dist"
mkdir -p "$OUT"
if (( candidate )); then OUT="$(mktemp -d "$OUT/candidate-$VERSION.XXXXXXXX")"; fi
NAME="Pico-$VERSION.dmg"
DMG="$OUT/$NAME"
[[ ! -e "$DMG" && ! -L "$DMG" ]] || die "Already exists: $DMG. Use --candidate for a separate test build."
if (( ! reuse )); then zsh "$ROOT/Scripts/build-app.sh"; fi

APP="$ROOT/Pico.app"
verify_app() {
  local bundle="$1"
  [[ ! -L "$bundle" && -x "$bundle/Contents/MacOS/Pico" ]] || die "Missing Pico executable"
  codesign --verify --deep --strict "$bundle"
  cmp Resources/Info.plist "$bundle/Contents/Info.plist"
  [[ "$(plist CFBundleIdentifier "$bundle/Contents/Info.plist")" == com.asiyoua.pico ]] || die "Unexpected bundle identifier"
  cmp LICENSE "$bundle/Contents/Resources/LICENSE"
  lipo -verify_arch arm64 "$bundle/Contents/MacOS/Pico"
}
verify_app "$APP"

WORK="$(mktemp -d "$OUT/.pack.XXXXXXXX")"
STAGE="$WORK/stage"
IMAGE="$WORK/$NAME"
# Keep the mount outside WORK so cleanup can never recurse into the volume.
MOUNT="$(mktemp -d "$OUT/.mount.XXXXXXXX")"
mounted=0
modern=0
if diskutil image attach --help 2>&1 | grep 'mountPoint' >/dev/null; then modern=1; fi
detach_image() {
  if (( modern )); then diskutil eject "$MOUNT"; else hdiutil detach "$MOUNT"; fi
}
cleanup() {
  if (( mounted )); then
    detach_image || { echo "Unmount manually: $MOUNT" >&2; return 1; }
  fi
  if [[ -d "$MOUNT" ]]; then rmdir "$MOUNT"; fi
  swift - "$WORK" <<'SWIFT'
import Foundation
try FileManager.default.removeItem(atPath: CommandLine.arguments[1])
SWIFT
}
trap cleanup EXIT
mkdir "$STAGE"
ditto "$APP" "$STAGE/Pico.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname Pico -srcfolder "$STAGE" -format UDZO "$IMAGE"
PROFILE="${NOTARY_PROFILE:-}"
if [[ -n "$PROFILE" ]]; then
  xcrun notarytool submit "$IMAGE" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$IMAGE"
  xcrun stapler validate "$IMAGE"
else
  echo "Notarization not requested."
fi
hdiutil verify "$IMAGE"
if (( modern )); then
  diskutil image attach --readOnly --nobrowse --mountPoint "$MOUNT" "$IMAGE"
else
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" "$IMAGE"
fi
mounted=1
[[ "$(readlink "$MOUNT/Applications")" == /Applications ]] || die "Missing Applications link"
verify_app "$MOUNT/Pico.app"
diff -qr "$APP" "$MOUNT/Pico.app"
detach_image
mounted=0
# Publish only the fully verified image. A concurrent build cannot overwrite it.
ln -h "$IMAGE" "$DMG"
echo "Verified Pico $VERSION ($BUILD)"
shasum -a 256 "$DMG"
