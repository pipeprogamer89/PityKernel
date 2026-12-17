#!/usr/bin/env bash
# Build and sign PityKernel Manager with the Android SDK tools (no Gradle).
#
# Requirements:
#   - Android SDK with build-tools 34.0.0 and platform android-34
#   - JDK 8+ (javac), zip
#
# Environment:
#   ANDROID_HOME        SDK root (default: $HOME/Android/Sdk)
#   BUILD_TOOLS         build-tools dir (default: $ANDROID_HOME/build-tools/34.0.0)
#   PITYKEYSTORE        signing keystore (default: ./keystore/pitykernel.jks)
#   PITYKEYSTORE_PASS   keystore/key password (default: pitykernel)
#   PITYKEYSTORE_ALIAS  key alias (default: pitykernel)
#
# A local development keystore is generated on first run. It is NOT committed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
BT="${BUILD_TOOLS:-$SDK/build-tools/34.0.0}"
PLATFORM="$SDK/platforms/android-34/android.jar"
OUT="$ROOT/build"
APK_NAME="PityKernelManager"
KS="${PITYKEYSTORE:-$ROOT/keystore/pitykernel.jks}"
KS_PASS="${PITYKEYSTORE_PASS:-pitykernel}"
KS_ALIAS="${PITYKEYSTORE_ALIAS:-pitykernel}"

[ -f "$PLATFORM" ] || { echo "!! missing $PLATFORM (set ANDROID_HOME)"; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/res" "$OUT/classes" "$OUT/gen" "$OUT/dex"

echo "== aapt2 compile"
"$BT/aapt2" compile --dir "$ROOT/app/src/main/res" -o "$OUT/res.zip"

echo "== aapt2 link"
"$BT/aapt2" link \
  -o "$OUT/base.apk" \
  -I "$PLATFORM" \
  --manifest "$ROOT/app/src/main/AndroidManifest.xml" \
  --java "$OUT/gen" \
  --min-sdk-version 31 \
  --target-sdk-version 34 \
  --version-code 3 \
  --version-name 1.2.0 \
  "$OUT/res.zip"

echo "== javac"
find "$ROOT/app/src/main/java" "$OUT/gen" -name '*.java' > "$OUT/sources.txt"
javac -source 8 -target 8 -parameters -encoding UTF-8 \
  -classpath "$PLATFORM" \
  -d "$OUT/classes" @"$OUT/sources.txt"

echo "== d8"
find "$OUT/classes" -name '*.class' > "$OUT/classes.txt"
"$BT/d8" --release --min-api 31 --lib "$PLATFORM" \
  --output "$OUT/dex" @"$OUT/classes.txt"

echo "== package"
cp "$OUT/base.apk" "$OUT/$APK_NAME-unsigned.apk"
(cd "$OUT/dex" && zip -q -X "$OUT/$APK_NAME-unsigned.apk" classes.dex)

echo "== zipalign"
"$BT/zipalign" -f -p 4 "$OUT/$APK_NAME-unsigned.apk" "$OUT/$APK_NAME-aligned.apk"

echo "== keystore"
mkdir -p "$(dirname "$KS")"
if [ ! -f "$KS" ]; then
  keytool -genkeypair -v -keystore "$KS" -storepass "$KS_PASS" -keypass "$KS_PASS" \
    -alias "$KS_ALIAS" -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=PityKernel Manager, OU=PityKernel, O=PityKernel, L=flashlmdd, C=AR" >/dev/null
fi

echo "== apksigner"
"$BT/apksigner" sign --ks "$KS" --ks-pass "pass:$KS_PASS" \
  --key-pass "pass:$KS_PASS" --ks-key-alias "$KS_ALIAS" \
  --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true \
  --out "$OUT/$APK_NAME.apk" "$OUT/$APK_NAME-aligned.apk"

"$BT/apksigner" verify --print-certs "$OUT/$APK_NAME.apk" | head -5
ls -lh "$OUT/$APK_NAME.apk"
