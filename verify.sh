#!/bin/sh
# Run from a clean checkout. Device tests are explicit and use disposable QA identities.
set -eu
cd "$(dirname "$0")"
case "${1:-fast}" in
    fast|mac|apple|android) ;;
    *) echo "Usage: sh verify.sh [fast|mac|apple|android emulator-PORT]" >&2; exit 2 ;;
esac
python3 design/generate.py --check
(cd portable && node test.js && python3 -B test_mcp.py)
case "${1:-fast}" in
    mac)
        out="$(mktemp -d)/checklist"
        sh standup/verify.sh "$out"
        (cd portable && python3 -B exchange_test.py "$out/cli-fixture" &&
            swiftc -swift-version 6 -warnings-as-errors WebTests.swift -o "$out/web-tests" &&
            "$out/web-tests" --narrow &&
            "$out/web-tests" "$out/web.png")
        echo "Verified build and previews in $out"
        ;;
    apple) sh apple/verify.sh ;;
    android) sh portable/android/test.sh "${2:?Supply a disposable emulator serial}" ;;
esac
