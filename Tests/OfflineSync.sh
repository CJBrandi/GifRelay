#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
fixtures=$(mktemp -d)
trap 'rm -rf "$fixtures"' EXIT
ffmpeg -loglevel error -f lavfi -i testsrc2=size=64x64:rate=8 -t 1 -c:v libx264 "$fixtures/sample.mp4"
ffmpeg -loglevel error -i "$fixtures/sample.mp4" "$fixtures/sample.gif"
swiftc Tests/OfflineSync.swift Shared/BluetoothArchive.swift Shared/GIFLibrary.swift Shared/DiscordExport.swift PhoneApp/DiscordImport.swift -o "$fixtures/test"
"$fixtures/test" "$fixtures"
