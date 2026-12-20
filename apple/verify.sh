#!/bin/sh
set -eu
case "${RESULT_BUNDLE:-}" in
    ""|/*) ;;
    *) RESULT_BUNDLE="$PWD/$RESULT_BUNDLE" ;;
esac
cd "$(dirname "$0")"
python3 ../design/generate.py --check
out="$(mktemp -d)"
cleanup() {
    if [ -n "${test_prefix:-}" ]; then
        for bundle in "$test_prefix" "$test_prefix.ChecklistUITests.xctrunner"; do
            xcrun simctl uninstall "$SIMULATOR_ID" "$bundle" >/dev/null 2>&1 || true
        done
    fi
    rm -rf "$out"
}
test_prefix=
trap cleanup EXIT
swiftc -swift-version 6 -warnings-as-errors -parse-as-library SharedList.swift MobileStore.swift SharedTests.swift -o "$out/tests"
"$out/tests"
if [ -n "${SIMULATOR_ID:-}" ]; then
    # Give each run a fresh app and App Group, separate from any installed list.
    test_prefix="org.nafisk.checklist.qa.$(uuidgen)"
    set -- -project Checklist.xcodeproj -scheme Checklist -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
        -parallel-testing-enabled NO "CHECKLIST_PREFIX=$test_prefix"
    if [ -n "${RESULT_BUNDLE:-}" ]; then
        set -- "$@" -resultBundlePath "$RESULT_BUNDLE"
    fi
    xcodebuild "$@" test
else
    xcodebuild -project Checklist.xcodeproj -scheme Checklist -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build-for-testing
fi
