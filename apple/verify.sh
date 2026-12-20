#!/bin/sh
set -eu
cd "$(dirname "$0")"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 6 -warnings-as-errors -parse-as-library SharedList.swift MobileStore.swift SharedTests.swift -o "$out/tests"
"$out/tests"
if [ -n "${SIMULATOR_ID:-}" ]; then
    xcodebuild -project Checklist.xcodeproj -scheme Checklist -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO test
else
    xcodebuild -project Checklist.xcodeproj -scheme Checklist -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing
fi
