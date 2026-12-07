#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
if [[ "$configuration" != release && "$configuration" != debug ]]; then
    echo "Usage: $0 [release|debug]" >&2
    exit 1
fi
# Icon Composer assets require the full Xcode toolchain.
if ! xcrun --find actool >/dev/null 2>&1 && [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
# A writable cache also works in restricted development environments.
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-module-cache}"
swift build --build-system native -c "$configuration" --cache-path "$PWD/.build/swiftpm-cache" --disable-sandbox
bin_dir="$(swift build --build-system native -c "$configuration" --show-bin-path --disable-sandbox)"
app="$PWD/build/Otosata.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Replace the inode so rebuilding cannot invalidate a running app's code pages.
cp "$bin_dir/Otosata" "$app/Contents/MacOS/Otosata.new"
mv -f "$app/Contents/MacOS/Otosata.new" "$app/Contents/MacOS/Otosata"
cp Resources/Info.plist "$app/Contents/Info.plist"
icon_plist="$PWD/.build/Otosata-icon-info.plist"
xcrun actool Resources/Otosata.icon --compile "$app/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target 13.0 \
    --app-icon Otosata --output-partial-info-plist "$icon_plist"
/usr/libexec/PlistBuddy -c "Merge '$icon_plist'" "$app/Contents/Info.plist"
codesign --force --options runtime --entitlements Resources/Otosata.entitlements \
    --sign "${CODE_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
# Notify Finder when rebuilding an existing app bundle in place.
touch "$app"
echo "Built: $app"
