#!/bin/sh
# Run from any directory. Pass a new output directory to keep the signed build and previews.
set -eu
if [ "$#" -eq 0 ]; then
    out=$(mktemp -d)
else
    mkdir "$1"
    out=$(cd "$1" && pwd)
fi
cd "$(dirname "$0")"
. ./sources.sh
python3 ../design/generate.py --check
bundle="$out/Checklist.app"
sh build.sh "$bundle"
codesign --verify --strict --deep "$bundle"
plutil -lint "$bundle/Contents/Info.plist" widget/Info.plist
for key in CFBundleShortVersionString CFBundleVersion; do
    test "$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")" = "$(plutil -extract "$key" raw widget/Info.plist)"
done
# Avoid registering a second widget or a second handler for live links.
probe="$out/Fixture.app"
mkdir -p "$probe/Contents"
test ! -e "$bundle/Contents/Resources/test.js"
mkdir "$probe/Contents/MacOS"
cp -R "$bundle/Contents/Resources" "$bundle/Contents/Info.plist" "$probe/Contents/"
cp test.js "$probe/Contents/Resources/"
swiftc -DSELF_TEST -swift-version 6 -warnings-as-errors $app_sources -o "$probe/Contents/MacOS/Standup"
plutil -replace CFBundleIdentifier -string local.nafis.organizer.testhost "$probe/Contents/Info.plist"
plutil -remove CFBundleURLTypes "$probe/Contents/Info.plist"
codesign --force --sign - "$probe"
cleanup() {
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$probe" || true
}
trap cleanup EXIT
CHECKLIST_TEST_OUTPUT="$out" "$probe/Contents/MacOS/Standup" --self-test > "$out/self-test.log" || { cat "$out/self-test.log"; exit 1; }
cat "$out/self-test.log"
grep -q 'PASS: widget link check' "$out/self-test.log"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $widget_sources widget/Preview.swift -o "$out/preview"
"$out/preview" "$out"
echo "PASS: widget ranking, Today-only paging, next appointment, stale dates and seventeen layouts with pixel checks at 1x and 2x"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $core_sources StoreTests.swift -o "$out/store-tests"
"$out/store-tests"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $core_sources RepositoryTests.swift -o "$out/repo-tests"
"$out/repo-tests"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $core_sources StorageUI.swift StorageUITests.swift -o "$out/ui-tests"
"$out/ui-tests"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library $core_sources ReviewUI.swift SuggestionTests.swift ProposalTests.swift -o "$out/proposal-tests"
if [ "$#" -gt 0 ]; then
    "$out/proposal-tests" "$out"
    test -s "$out/review.png" && test -s "$out/restore.png" || exit 1
else
    "$out/proposal-tests"
fi
cli="$probe/Contents/MacOS/Standup"
"$cli" --render-html < ../examples/brief.json > "$out/brief-example.html"
grep -q 'Review the project timeline' "$out/brief-example.html"
printf '%s' '{"date":"2026-12-19","groups":[[],[["</script><b>literal",false,"",""]],[]]}' | "$cli" --render-html > "$out/escaped.html"
grep -Fq '\u003cb>literal' "$out/escaped.html"
if printf '%s' '{"groups":[]}' | "$cli" --render-html > "$out/invalid.html" 2>/dev/null; then
    echo "Invalid input accepted" >&2
    exit 1
fi
test ! -s "$out/invalid.html"
echo "PASS: standalone HTML, safe task text and failed render without output"
swiftc -swift-version 6 -warnings-as-errors InlineTests.swift -o "$out/inline-tests"
"$out/inline-tests" "$out"
python3 -B ../portable/inline-review/test_compact.py > "$out/compact.html"
for width in 360 728; do "$out/inline-tests" "$out" "$width"; done
echo "$out"
swiftc -DCLI_FIXTURE -swift-version 6 -warnings-as-errors $app_sources -o "$out/cli-fixture"
cp ../assets/standup.html "$out/standup.html"
/usr/bin/python3 -IB ProposalCLI.py "$out/cli-fixture"
