#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
SDK=${ANDROID_HOME:-/opt/project-workbench/android/sdk}
BT="$SDK/build-tools/35.0.0"
JAR="$SDK/platforms/android-35/android.jar"
KEYDIR=${READERX_WIFI_KEYDIR:-$HOME/.readerx-wifi-signing}
mkdir -p "$KEYDIR"; chmod 700 "$KEYDIR"
if [ ! -f "$KEYDIR/release.p12" ]; then
  umask 077
  test ! -e "$KEYDIR/password"
  openssl rand -hex 32 >"$KEYDIR/password"
  keytool -genkeypair -alias readerx-wifi -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=ReaderX Wi-Fi Bridge' -storetype PKCS12 -keystore "$KEYDIR/release.p12" -storepass:file "$KEYDIR/password" -keypass:file "$KEYDIR/password" >/dev/null 2>&1
fi
test -f "$KEYDIR/password"
D=$(mktemp -d);trap 'rm -rf "$D"' EXIT
mkdir "$D/classes" "$D/dex"
javac --release 8 -classpath "$JAR" -d "$D/classes" $(find src -name '*.java' -type f)
jar cf "$D/classes.jar" -C "$D/classes" .
"$BT/d8" --min-api 23 --lib "$JAR" --output "$D/dex" "$D/classes.jar"
"$BT/aapt" package -f -M AndroidManifest.xml -I "$JAR" -F "$D/unsigned.apk"
(cd "$D/dex"; zip -q "$D/unsigned.apk" classes.dex)
"$BT/zipalign" -f 4 "$D/unsigned.apk" "$D/aligned.apk"
"$BT/apksigner" sign --ks "$KEYDIR/release.p12" --ks-key-alias readerx-wifi --ks-pass "file:$KEYDIR/password" --v4-signing-enabled false --out ../artifacts/ReaderX-WiFi-Bridge-1.0.apk "$D/aligned.apk"
"$BT/apksigner" verify --verbose --print-certs ../artifacts/ReaderX-WiFi-Bridge-1.0.apk
sha256sum ../artifacts/ReaderX-WiFi-Bridge-1.0.apk
