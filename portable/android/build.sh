#!/bin/sh
set -eu
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
tools="$sdk/build-tools/34.0.0"
platform="$sdk/platforms/android-34/android.jar"
mkdir "$1"
out=$(cd "$1" && pwd)
mkdir "$out/classes"
"$tools/aapt2" compile --dir res -o "$out/res.zip"
"$tools/aapt2" link -I "$platform" --manifest AndroidManifest.xml --java "$out" -o "$out/app.apk" "$out/res.zip"
javac --release 11 -classpath "$platform" -d "$out/classes" ./*.java "$out/org/nafisk/checklist/R.java"
"$tools/d8" --min-api 29 --lib "$platform" --output "$out" "$out"/classes/org/nafisk/checklist/*.class
cd "$out"
zip -q app.apk classes.dex
"$tools/zipalign" 4 app.apk aligned.apk
umask 077
keytool -genkeypair -alias debug -keyalg RSA -dname CN=LocalDebug -validity 30 -keystore debug.jks -storepass android -keypass android >/dev/null
"$tools/apksigner" sign --ks debug.jks --ks-pass pass:android --out Checklist.apk aligned.apk
"$tools/apksigner" verify Checklist.apk
