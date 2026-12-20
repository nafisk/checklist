#!/bin/sh
set -eu
destination=${2:-}
case "$destination" in ""|/*) ;; *) destination="$PWD/$destination" ;; esac
cd "$(dirname "$0")"
serial="${1:?Supply a disposable emulator serial}"
case "$serial" in emulator-[0-9]*) ;; *) exit 1 ;; esac
adb="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp -R res *.java tests/WidgetTest.java build.sh AndroidManifest.xml "$out/"
mkdir -p "$out/res/raw"
cp ../../design/contracts.json "$out/res/raw/contracts.json"
cd "$out"
# A separate package keeps synthetic edits out of the user's installed app.
python3 - <<'PY'
from pathlib import Path
for file in [Path('AndroidManifest.xml'),*Path().glob('*.java')]:
    text=file.read_text().replace('org.nafisk.checklist','org.nafisk.checklist.qa')
    if file.name == 'AndroidManifest.xml':
        assert text.count('<application ') == 1
        text=text.replace('<application ', '<application android:debuggable="true" ')
    file.write_text(text.replace('</manifest>', '<instrumentation android:name=".WidgetTest" android:targetPackage="org.nafisk.checklist.qa"/></manifest>'))
p=Path('build.sh')
p.write_text(p.read_text().replace('/nafisk/checklist/','/nafisk/checklist/qa/'))
PY
if "$adb" -s "$serial" shell pm path org.nafisk.checklist.qa |grep -q '^package:'; then
    echo "Use an emulator without the QA package." >&2
    exit 1
fi
sh build.sh "$out/result"
"$adb" -s "$serial" install --no-incremental result/Checklist.apk
trap '"$adb" -s "$serial" uninstall org.nafisk.checklist.qa; rm -rf "$out"' EXIT
"$adb" -s "$serial" shell am instrument -w org.nafisk.checklist.qa/.WidgetTest > "$out/test.log"
cat "$out/test.log"
grep -q '^INSTRUMENTATION_RESULT: result=PASS Android' "$out/test.log"

if [ -n "$destination" ]; then
    "$adb" -s "$serial" exec-out run-as org.nafisk.checklist.qa cat files/home.png > "$out/home.png"
    python3 -c 'assert open("home.png","rb").read(8) == bytes.fromhex("89504e470d0a1a0a")'
    cp "$out/home.png" "$destination"
fi
