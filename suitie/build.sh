#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
output="${1:-../artifacts/随贴}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/suitie-build.XXXXXXXX")"
cache="${SWIFT_MODULE_CACHE_PATH:-$work/modules}"
app="$work/随贴.app"
resources="$app/Contents/Resources"
mkdir -p "$cache" "$resources/zh-Hans.lproj" "$resources/zh-Hant.lproj" "$work/AppIcon.iconset" "$app/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$app/Contents/Info.plist"
cat > "$resources/zh-Hans.lproj/InfoPlist.strings" <<'CN'
"CFBundleDisplayName" = "随贴";
"NSPasteboardUsageDescription" = "开启记录后，随贴会读取新复制的内容并将历史保存在此 Mac 上。";
CN
cat > "$resources/zh-Hant.lproj/InfoPlist.strings" <<'TW'
"CFBundleDisplayName" = "隨貼";
"NSPasteboardUsageDescription" = "開啟記錄後，隨貼會讀取新複製的內容並將歷史保存在此 Mac 上。";
TW
swift -module-cache-path "$cache" Tools/Icon.swift "$work/AppIcon.iconset"
iconutil -c icns -o "$resources/AppIcon.icns" "$work/AppIcon.iconset"
for arch in arm64 x86_64; do
    echo "正在编译 $arch"
    swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization -module-cache-path "$cache" \
        -target "$arch-apple-macos13.0" Sources/*.swift -o "$work/Suitie-$arch"
done
lipo -create "$work/Suitie-arm64" "$work/Suitie-x86_64" -output "$app/Contents/MacOS/Suitie"
codesign --force --sign - --identifier app.suitie.clipboard "$app"
codesign --verify --deep --strict --all-architectures "$app"
ditto -c -k --keepParent "$app" "$work/随贴.zip"
if [[ -e "$output/随贴.app" ]]; then
    identifier="$(plutil -extract CFBundleIdentifier raw "$output/随贴.app/Contents/Info.plist")"
    [[ "$identifier" == app.suitie.clipboard ]] || { echo "目标路径已存在其他应用。"; exit 1; }
    mv "$output/随贴.app" "$work/previous.app"
fi
mv "$app" "$output/"
mv "$work/随贴.zip" "$output/"
cd "$output"
shasum -a 256 随贴.zip > 随贴.zip.sha256
shasum -a 256 -c 随贴.zip.sha256
echo "已生成 $output/随贴.app 和 $output/随贴.zip"
