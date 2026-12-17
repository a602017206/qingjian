#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/suitie-tests.XXXXXXXX")"
cache="${SWIFT_MODULE_CACHE_PATH:-$tmp/modules}"
target="$(uname -m)-apple-macos13.0"
mkdir -p "$cache"
compile=(swiftc -swift-version 5 -parse-as-library -target "$target" -module-cache-path "$cache")
if [[ "${1:-}" == "--full-screen" ]]; then
    shift
    "${compile[@]}" -D SUITIE_TEST Sources/*.swift Tests/FullScreenTests.swift -o "$tmp/screen"
    "$tmp/screen" "$@"
    exit 0
fi
if ! command -v ffmpeg >/dev/null; then
    echo "验证需要 ffmpeg 生成短视频样本。"
    exit 1
fi
ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i testsrc2=size=320x180:duration=1:rate=15 \
    -c:v libx264 -pix_fmt yuv420p "$tmp/fixture.mp4"
"${compile[@]}" Sources/Words.swift Sources/History.swift Tests/HistoryTests.swift -o "$tmp/verify"
"$tmp/verify" "$tmp/fixture.mp4"
"${compile[@]}" -D SUITIE_TEST Sources/*.swift Tests/OCRTests.swift -o "$tmp/ocr"
"$tmp/ocr"
if [[ "${1:-}" != "--no-ui" ]]; then
    "${compile[@]}" -D SUITIE_TEST Sources/*.swift Tests/InterfaceTests.swift -o "$tmp/interface"
    "$tmp/interface" "$tmp/fixture.mp4" "$tmp/previews"
    echo "窗口检查图位于 $tmp/previews"
fi
