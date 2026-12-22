#!/bin/bash
# Builds both apps and packs them into dist/notch-music-arm64.zip.
# Needs Xcode and Node.js 22 or newer.
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
out="$root/dist/notch-music"

rm -rf dist
mkdir -p build "$out/licenses"

build_notch() {
  xcodebuild -project boring.notch/boringNotch.xcodeproj -scheme boringNotch -configuration Release \
    -derivedDataPath build/notch ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
}

build_player() {
  cd pear-desktop
  npx -y pnpm@12 install --frozen-lockfile
  npx -y pnpm@12 build
  npx -y pnpm@12 exec electron-builder --mac dir:arm64 -p never
}

echo "Building both apps. Logs: build/notch.log and build/player.log"
build_notch > build/notch.log 2>&1 & notch=$!
(build_player) > build/player.log 2>&1 & player=$!
wait $notch || { echo "Boring Notch failed, see build/notch.log" >&2; exit 1; }
wait $player || { echo "YouTube Music failed, see build/player.log" >&2; exit 1; }

ditto "build/notch/Build/Products/Release/Boring Notch.app" "$out/Boring Notch.app"
ditto "pear-desktop/pack/mac-arm64/YouTube Music.app" "$out/YouTube Music.app"

# Debug symbols contain the paths of the computer that built them
strip -S "$out/Boring Notch.app/Contents/MacOS/Boring Notch" \
  "$out/Boring Notch.app/Contents/XPCServices/BoringNotchXPCHelper.xpc/Contents/MacOS/BoringNotchXPCHelper"

# Not an Apple signature, but without a complete one macOS calls a downloaded app damaged
for app in "$out"/*.app; do
  codesign --force --deep --sign - "$app"
  codesign --verify --deep --strict "$app"
done

cp install.sh README.md "$out/"
cp boring.notch/LICENSE "$out/licenses/boring.notch-LICENSE"
cp boring.notch/THIRD_PARTY_LICENSES "$out/licenses/boring.notch-THIRD_PARTY_LICENSES"
cp pear-desktop/license "$out/licenses/pear-desktop-LICENSE"
echo "https://github.com/Micosz/notch-music/tree/$(git rev-parse HEAD)" > "$out/licenses/source.txt"

ditto -c -k --keepParent "$out" dist/notch-music-arm64.zip
shasum -a 256 dist/notch-music-arm64.zip
