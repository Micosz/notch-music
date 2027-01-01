#!/bin/bash
# Installs the two apps next to this script. Apps they replace go to the Trash.
set -euo pipefail
cd "$(dirname "$0")"
dest="${1:-/Applications}"
apps=("YouTube Music" "Selenotch")

[[ $(uname -m) == arm64 ]] || { echo "ใช้ได้เฉพาะ Mac ชิป Apple (M1 ขึ้นไป)" >&2; exit 1; }
(( $(sw_vers -productVersion | cut -d. -f1) >= 14 )) || { echo "ต้องใช้ macOS 14 ขึ้นไป" >&2; exit 1; }

# Check everything before touching the installed apps
for app in "${apps[@]}"; do
  [[ -d "$app.app" ]] || { echo "ไม่เจอ $app.app ข้างๆ สคริปต์นี้ โหลดไฟล์ zip จากหน้า Releases ก่อน" >&2; exit 1; }
  codesign --verify --deep --strict "$app.app" || { echo "$app.app ไม่สมบูรณ์ ลองโหลดใหม่" >&2; exit 1; }
done

# Quits the app and leaves a copy of it in the Trash
to_trash() {
  local app="$1" target="$dest/$1.app"
  [[ -e "$target" ]] || return 0
  if pgrep -f "$target/Contents/MacOS/" > /dev/null; then
    echo "กำลังปิด $app"
    osascript -e "tell application \"$target\" to quit" || true
    for _ in {1..20}; do pgrep -f "$target/Contents/MacOS/" > /dev/null || break; sleep 0.5; done
    ! pgrep -f "$target/Contents/MacOS/" > /dev/null || { echo "ปิด $app ไม่ได้ ปิดเองแล้วรันใหม่" >&2; exit 1; }
  fi
  ditto "$target" "$HOME/.Trash/$app $(date +%Y-%m-%d-%H%M%S).app"
  echo "ย้าย $app ตัวเดิมไปถังขยะแล้ว"
}

# The notch's name before it became Selenotch. macOS takes the two for the same app, so only one can stay
to_trash "Boring Notch"
rm -rf "$dest/Boring Notch.app"
for app in "${apps[@]}"; do
  to_trash "$app"
  # In place, as the entry that opens it at login would follow a moved app to the Trash
  rsync -a --delete "$app.app/" "$dest/$app.app/"
  echo "ติดตั้ง $app แล้ว"
done

echo
echo "เสร็จแล้ว ขั้นต่อไปดูหัวข้อ \"เปิดครั้งแรก\" ใน README.md"
