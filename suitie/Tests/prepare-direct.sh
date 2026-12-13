#!/bin/bash
# 构建独立的手动验证环境，不自动取用系统剪贴板或触发按键。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/suitie-direct-XXXXXXXX")"
cache="${SWIFT_MODULE_CACHE_PATH:-$work/modules}"
app="$work/随贴接收台.app"
resources="$app/Contents/Resources"
mkdir -p "$cache" "$resources" "$app/Contents/MacOS"
compile=(swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" -module-cache-path "$cache")
media=(ffmpeg -nostdin -hide_banner -loglevel error)
"${media[@]}" -f lavfi -i testsrc2=size=480x270:duration=2:rate=24 -c:v libx264 -pix_fmt yuv420p "$work/随贴视频.mp4"
"${media[@]}" -ss 0.45 -i "$work/随贴视频.mp4" -frames:v 1 -update 1 "$work/随贴图片.png"
"${compile[@]}" Sources/Words.swift Sources/History.swift Tests/DirectPasteSamples.swift -o "$work/prepare"
"$work/prepare" "$work" "$work/随贴图片.png" "$work/随贴视频.mp4" > "$resources/digests.txt"
rgba="$("${media[@]}" -i "$work/随贴图片.png" -pix_fmt rgba -f rawvideo - | shasum -a 256 | cut -d ' ' -f 1)"
python3 - "$resources" "$rgba" <<'PY'
import json,pathlib,sys
target=pathlib.Path(sys.argv[1])
digests={name:sha for name,_,sha in (line.split() for line in (target/'digests.txt').read_text().splitlines())}
digests['rgba']=sys.argv[2]
(target/'Receive.html').write_text(pathlib.Path('Tests/Receive.html').read_text().replace('__SAMPLES__',json.dumps(digests)))
PY
cat > "$app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Receiver</string>
<key>CFBundleIdentifier</key><string>app.suitie.test.receiver</string>
<key>CFBundleName</key><string>随贴接收台</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPasteboardUsageDescription</key><string>仅在内存中暂存和还原测试前的剪贴板。</string>
</dict></plist>
EOF
"${compile[@]}" Tests/PasteReceiver.swift -o "$app/Contents/MacOS/Receiver"
codesign -s - -f "$app"
codesign --verify --deep --strict "$app"
printf '临时测试目录为 %s\n' "$work"
printf '请先退出运行中的随贴，再在当前目录执行以下命令。将结尾的应用路径换成待测版本。\n'
printf 'open -n --env HOME=%q --env CFFIXED_USER_HOME=%q ./output/随贴.app\n' "$work" "$work"
printf 'open %q/随贴接收台.app\n' "$work"
