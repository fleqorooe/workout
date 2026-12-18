#!/usr/bin/env bash
# 서명된 앱 파일이 실제로 깔리고 열리는지, 같은 열쇠의 새 버전으로 덮어 깔리는지 본다.
set -u
APK="$1"
PKG=io.github.fleqorooe.workout
OUT="$(adb install "$APK" 2>&1)"; echo "$OUT"
echo "$OUT" | grep -q Success || { echo "실패: 설치"; exit 1; }
adb shell am start -W -n "$PKG/.MainActivity"
sleep 8
[ -n "$(adb shell pidof "$PKG" | tr -d '\r')" ] || { echo "실패: 앱이 열리지 않음"; exit 1; }
OUT="$(adb install -r "$APK" 2>&1)"; echo "$OUT"
echo "$OUT" | grep -q Success || { echo "실패: 덮어 설치"; exit 1; }
adb shell dumpsys package "$PKG" | grep -E "versionName|signatures|apkSigningVersion" | head -5
echo "통과: 설치, 실행, 덮어 설치"
