#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
fixtures=$(mktemp -d)
trap 'rm -rf "$fixtures"' EXIT
ffmpeg -loglevel error -f lavfi -i testsrc2=size=64x64:rate=8 -t 1 -c:v libx264 "$fixtures/sample.mp4"
ffmpeg -loglevel error -i "$fixtures/sample.mp4" "$fixtures/sample.gif"
for ext in gif png jpg; do
    ffmpeg -loglevel error -i "$fixtures/sample.mp4" -frames:v 1 "$fixtures/still.$ext"
done
# Single-pixel WebP for ffmpeg builds without a WebP encoder.
printf '%s' 'UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA' | base64 -D > "$fixtures/still.webp"
swiftc Tests/OfflineSync.swift Shared/SyncFrame.swift Shared/GIFLibrary.swift Shared/DiscordExport.swift PhoneApp/DiscordImport.swift -o "$fixtures/test"
"$fixtures/test" "$fixtures"
