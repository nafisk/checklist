#!/bin/sh
set -eu
cd "$(dirname "$0")"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 6 -warnings-as-errors -parse-as-library SharedList.swift MobileStore.swift SharedTests.swift -o "$out/tests"
"$out/tests"
if [ -n "${SIMULATOR_ID:-}" ]; then
    # Give each run a fresh app and App Group, separate from any installed list.
    set -- -project Checklist.xcodeproj -scheme Checklist -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
        -parallel-testing-enabled NO "CHECKLIST_PREFIX=org.nafisk.checklist.qa.$(uuidgen)"
    if [ -n "${RESULT_BUNDLE:-}" ]; then
        set -- "$@" -resultBundlePath "$RESULT_BUNDLE"
    fi
    xcodebuild "$@" test
else
    xcodebuild -project Checklist.xcodeproj -scheme Checklist -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing
fi
