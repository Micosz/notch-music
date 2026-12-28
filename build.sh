#!/bin/bash
# Builds both apps and packs them into notch-music-arm64.zip.
# Everything it makes goes to ~/Library/Caches/notch-music, so the repo can live in Google Drive.
# Needs Xcode and Node.js 22 or newer.
set -euo pipefail
cd "$(dirname "$0")"
work="$HOME/Library/Caches/notch-music"
dist="$work/dist"
out="$dist/notch-music"

rm -rf "$dist"
mkdir -p "$work/pear-desktop" "$out/licenses"

build_notch() {
  xcodebuild -project boring.notch/boringNotch.xcodeproj -scheme boringNotch -configuration Release \
    -derivedDataPath "$work/notch" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
}

build_player() {
  rsync -a --delete --exclude /node_modules --exclude /dist --exclude /pack pear-desktop/ "$work/pear-desktop/"
  cd "$work/pear-desktop"
  npx -y pnpm@12 install --frozen-lockfile
  npx -y pnpm@12 build
  npx -y pnpm@12 exec electron-builder --mac dir:arm64 -p never
}

echo "Building both apps. Logs: $work/notch.log and $work/player.log"
build_notch > "$work/notch.log" 2>&1 & notch=$!
(build_player) > "$work/player.log" 2>&1 & player=$!
failed() {
  echo "$1 failed, see $2" >&2
  grep -E '(^|[^a-z])(error:|ERR)' "$2" | sort -u | head -n 20 >&2
  exit 1
}
wait $notch || failed "Boring Notch" "$work/notch.log"
wait $player || failed "YouTube Music" "$work/player.log"

ditto "$work/notch/Build/Products/Release/Boring Notch.app" "$out/Boring Notch.app"
ditto "$work/pear-desktop/pack/mac-arm64/YouTube Music.app" "$out/YouTube Music.app"

# Debug symbols contain the paths of the computer that built them
strip -S "$out/Boring Notch.app/Contents/MacOS/Boring Notch" \
  "$out/Boring Notch.app/Contents/XPCServices/BoringNotchXPCHelper.xpc/Contents/MacOS/BoringNotchXPCHelper"

cp install.sh README.md "$out/"
cp boring.notch/LICENSE "$out/licenses/boring.notch-LICENSE"
cp boring.notch/THIRD_PARTY_LICENSES "$out/licenses/boring.notch-THIRD_PARTY_LICENSES"
cp pear-desktop/license "$out/licenses/pear-desktop-LICENSE"
echo "https://github.com/Micosz/notch-music/tree/$(git rev-parse HEAD)" > "$out/licenses/source.txt"

# Google Drive tags files with its own ids; keep them out of the download
xattr -cr "$out"

# Not an Apple signature, but without a complete one macOS calls a downloaded app damaged
for app in "$out"/*.app; do
  identity=-
  # With a certificate of its own, macOS keeps the notch's permission when a newer build takes its place
  if [[ "$app" == */"Boring Notch.app" ]] && security find-identity -p codesigning | grep '"Notch Music Local"' > /dev/null; then
    identity="Notch Music Local"
  fi
  codesign --force --deep --sign "$identity" "$app"
  codesign --verify --deep --strict "$app"
done

ditto -c -k --keepParent "$out" "$dist/notch-music-arm64.zip"
shasum -a 256 "$dist/notch-music-arm64.zip"
echo "Install with: bash $out/install.sh"
