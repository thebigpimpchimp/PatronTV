#!/bin/bash
# Builds the phone app with just the Android SDK tools, so there's nothing else to download.
set -euo pipefail
cd "$(dirname "$0")"
tools=$(ls -d "$ANDROID_HOME"/build-tools/* | grep -vE 'rc|alpha|beta' | sort -V | tail -1)
platform=$(ls -d "$ANDROID_HOME"/platforms/android-* | grep -E 'android-[0-9]+(\.[0-9]+)?$' | sort -V | tail -1)
rm -rf build && mkdir -p build/{gen,classes}
"$tools/aapt2" compile --dir res -o build/res.zip
"$tools/aapt2" link build/res.zip -I "$platform/android.jar" --manifest AndroidManifest.xml --java build/gen \
  --min-sdk-version 28 --target-sdk-version 34 --version-code 2 --version-name 1.1 -o build/base.apk
javac -nowarn -source 17 -target 17 -classpath "$platform/android.jar" -d build/classes $(find src build/gen -name '*.java')
"$tools/d8" --release --min-api 28 --lib "$platform/android.jar" --output build $(find build/classes -name '*.class')
(cd build && zip -q base.apk classes.dex)
"$tools/zipalign" -f 4 build/base.apk build/aligned.apk
keytool -genkeypair -keystore build/key.jks -storepass password -keypass password -alias app -keyalg RSA -keysize 2048 \
  -validity 10000 -dname "CN=PatronTV" 2>/dev/null
"$tools/apksigner" sign --ks build/key.jks --ks-pass pass:password --out PatronTV-phone.apk build/aligned.apk
"$tools/apksigner" verify --print-certs PatronTV-phone.apk | head -2
