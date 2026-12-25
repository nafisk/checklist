#!/bin/sh
# The store deliberately refuses an unprotected list inside a Git checkout.
set -eu
umask 077
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d "${TMPDIR:-/tmp}/checklist-demo.XXXXXXXX")
cd "$here/../../standup"
. ./sources.sh
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $core_sources "$here/Demo.swift" -o "$out/sample"
cd "$here"
cp review.html server.py review_state.py test_demo.py "$out/"
"$out/sample" seed >/dev/null
printf '%s\n' "$out"
