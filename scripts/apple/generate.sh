#!/usr/bin/env bash
# Stages the Cartridge web bundle and generates apple/Cartridge.xcodeproj via pinned XcodeGen.
set -euo pipefail

XCODEGEN_VERSION=2.49.0
XCODEGEN_SHA256=ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53

root=$(cd "$(dirname "$0")/../.." && pwd)
web_out="$root/apple/Generated/web-bundle"
rm -rf "$web_out"
mkdir -p "$web_out"

for f in index.html app.js build-stamp.js config.js gamepad.js host-bridge.js osk.js romm.js rtc.js style.css; do
  if [ -f "$root/$f" ]; then
    cp "$root/$f" "$web_out/$f"
  fi
done

tools=${RUNNER_TEMP:-${TMPDIR:-/tmp}}/cartridge-xcodegen-$XCODEGEN_VERSION
binary=$tools/xcodegen/bin/xcodegen

if [ ! -x "$binary" ]; then
  mkdir -p "$tools"
  curl -fsSL --retry 3 --connect-timeout 20 -o "$tools/xcodegen.zip" \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
  actual=$(shasum -a 256 "$tools/xcodegen.zip" | awk '{print $1}')
  if [ "$actual" != "$XCODEGEN_SHA256" ]; then
    echo "::error::XcodeGen checksum mismatch: got $actual expected $XCODEGEN_SHA256" >&2
    exit 1
  fi
  unzip -q -o "$tools/xcodegen.zip" -d "$tools"
fi

"$binary" generate --quiet --spec "$root/apple/project.yml" --project "$root/apple"
echo "Generated apple/Cartridge.xcodeproj with bundled Cartridge web assets"
