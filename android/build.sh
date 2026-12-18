#!/usr/bin/env bash
# 안드로이드 앱 파일을 만든다. 깃허브의 빌드 기계에서 돈다 (안드로이드 개발 도구가 깔려 있는 곳).
set -euo pipefail
cd "$(dirname "$0")"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
[ -n "$SDK" ] || { echo "안드로이드 개발 도구를 찾지 못함"; exit 1; }
BT="$SDK/build-tools/$(ls "$SDK/build-tools" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1)"
PLAT="$SDK/platforms/$(ls "$SDK/platforms" | grep -E '^android-[0-9]+$' | sort -V | tail -1)"
JAR="$PLAT/android.jar"
if [ -n "${JAVA_HOME_17_X64:-}" ]; then export JAVA_HOME="$JAVA_HOME_17_X64"; export PATH="$JAVA_HOME/bin:$PATH"; fi
VER="$(tr -d '[:space:]' < version.txt)"
echo "도구: $BT / $PLAT / $(javac -version 2>&1) / 버전 $VER"

rm -rf build
mkdir -p build/gen build/classes build/dex

"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link -o build/base.apk -I "$JAR" --manifest AndroidManifest.xml -A assets \
  --java build/gen --min-sdk-version 26 --target-sdk-version 33 \
  --version-code "$VER" --version-name "$VER" build/res.zip

find src build/gen -name '*.java' > build/sources.txt
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$JAR" -Xlint:-options -d build/classes @build/sources.txt
jar cf build/classes.jar -C build/classes .
"$BT/d8" --release --lib "$JAR" --min-api 26 --output build/dex build/classes.jar

( cd build/dex && zip -q -X ../base.apk classes.dex )
"$BT/zipalign" -f -p 4 build/base.apk build/aligned.apk
# 여기서 만드는 것은 서명하지 않은 앱 파일이다. 서명 열쇠는 저장소에도 빌드 기계에도 두지 않고,
# 서명은 따로 해서 서명된 파일만 download/ 폴더에 올린다 (같은 열쇠여야 덮어 설치가 된다).
cp build/aligned.apk build/unsigned.apk

# 에뮬레이터 점검에만 쓰는 사본: 이번 빌드에서만 쓰고 버리는 임시 열쇠로 서명한다.
KS="build/test.jks"
KS_PASS="$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
export KS_PASS
keytool -genkeypair -keystore "$KS" -storetype PKCS12 -alias test -keyalg RSA -keysize 2048 \
  -validity 30 -storepass "$KS_PASS" -keypass "$KS_PASS" -dname "CN=test" >/dev/null 2>&1
"$BT/apksigner" sign --ks "$KS" --ks-key-alias test --ks-pass env:KS_PASS --key-pass env:KS_PASS \
  --out build/test.apk build/aligned.apk
rm -f "$KS"

echo "== 앱 정보"
"$BT/aapt2" dump badging build/test.apk | grep -E "^package|^sdkVersion|^targetSdkVersion|^uses-permission|^application-label:|^launchable-activity"
echo "== 들어 있는 파일"
unzip -v build/unsigned.apk | tail -n +4 | awk '{print $2, $NF}' | head -40
if unzip -v build/unsigned.apk | grep -E ' resources\.arsc$' | grep -qv 'Stored'; then echo "resources.arsc 가 압축되어 있음"; exit 1; fi
sha256sum build/unsigned.apk
ls -la build/unsigned.apk
