#!/usr/bin/env bash
# 에뮬레이터에 앱을 깔고 실제로 눌러 보는 점검. 결과는 build/test-summary.txt, 화면 사진은 build/shots/ 에 남긴다.
set -u
cd "$(dirname "$0")/.."
APK="${1:-build/test.apk}"
PKG=io.github.fleqorooe.workout
OUT=build
mkdir -p "$OUT/shots"
SUM="$OUT/test-summary.txt"
: > "$SUM"
say(){ echo "$1" | tee -a "$SUM"; }
pass(){ say "통과: $1"; }
fail(){ say "실패: $1"; }
info(){ say "참고: $1"; }
shot(){ adb exec-out screencap -p > "$OUT/shots/$1.png" 2>/dev/null || true; }
dump(){ adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb exec-out cat /sdcard/ui.xml > /tmp/ui.xml 2>/dev/null; }
texts(){ dump; python3 ci/ui.py texts /tmp/ui.xml; }
tap(){
  local xy=""
  for i in 1 2 3; do
    dump; xy="$(python3 ci/ui.py find /tmp/ui.xml "$1")"
    [ -n "$xy" ] && break
    sleep 2
  done
  [ -n "$xy" ] || return 1
  adb shell input tap $xy
}
notif(){ adb shell dumpsys notification --noredact 2>/dev/null | python3 ci/ui.py notif "$PKG"; }
left(){ notif | sed -n 's/.*제목=\[휴식 \([0-9]*\):\([0-9]*\) 남음\].*/\1 \2/p' | head -1 | awk '{print $1*60+$2}'; }
alive(){ [ -n "$(adb shell pidof "$PKG" | tr -d '\r')" ]; }

adb logcat -c || true
if adb install -r "$APK" 2>&1 | tee /tmp/install.txt | grep -q Success; then pass "설치"; else fail "설치: $(tr '\n' ' ' < /tmp/install.txt)"; exit 0; fi
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell locksettings set-disabled false || true
adb shell am start -W -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 10
if alive; then pass "앱이 열림"; else fail "앱이 열리자마자 꺼짐"; fi
shot 1-home
say "첫 화면 글자: $(texts)"
if [ -z "$(notif)" ]; then pass "운동 전에는 알림 없음"; else fail "운동 전인데 알림이 있음: $(notif)"; fi

if tap "이 루틴으로 시작"; then pass "처음 화면에서 루틴 고름"; sleep 3; shot 1b-routine-picked; else info "루틴 고르기 단추 없음"; fi
if tap "운동 시작"; then pass "운동 시작 누름"; else fail "운동 시작 단추를 못 찾음"; fi
sleep 4
shot 2-started
say "시작 뒤 화면 글자: $(texts)"
N="$(notif)"; say "$N"
if echo "$N" | grep -q "id=1 .*세트.*단추=\['세트 완료'\]"; then pass "운동을 시작하면 지금 할 세트 알림이 뜸"; else fail "운동 시작 뒤 알림이 기대와 다름"; fi

if tap "1세트 완료"; then pass "화면에서 1세트 완료 누름"; else fail "1세트 완료 단추를 못 찾음"; fi
sleep 3
shot 3-rest
N="$(notif)"; say "$N"
if echo "$N" | grep -q "휴식 .* 남음.*넘기기.*+15초"; then pass "세트를 끝내면 휴식 알림과 단추가 뜸"; else fail "휴식 알림이 기대와 다름"; fi
A="$(left)"

adb shell input keyevent KEYCODE_HOME
sleep 5
B="$(left)"
say "남은 시간: 처음 ${A:-?}초, 앱을 내린 뒤 ${B:-?}초"
if [ -n "${A:-}" ] && [ -n "${B:-}" ] && [ "$B" -lt "$A" ]; then pass "앱을 내려도 휴식 시간이 줄어듦"; else fail "앱을 내리면 휴식 시간이 안 줄어듦"; fi

adb shell input keyevent KEYCODE_SLEEP
sleep 8
C="$(left)"
say "화면을 끈 뒤 ${C:-?}초"
if [ -n "${B:-}" ] && [ -n "${C:-}" ] && [ "$C" -lt "$B" ]; then pass "화면이 꺼져도 휴식 시간이 줄어듦"; else fail "화면이 꺼지면 휴식 시간이 안 줄어듦"; fi
adb shell input keyevent KEYCODE_WAKEUP
sleep 2
shot 4-lockscreen
adb shell wm dismiss-keyguard || true
sleep 2

adb shell cmd statusbar expand-notifications
sleep 3
shot 5-shade-rest
# 휴식 중에는 알림이 1초마다 바뀌어 화면 글자를 읽을 수 없으므로, 단추는 자리(픽셀 6 화면 기준)로 누른다
D="$(left)"
adb shell input tap 399 969
sleep 2; E="$(left)"
say "+15초 전 ${D:-?}초, 뒤 ${E:-?}초"
if [ -n "${D:-}" ] && [ -n "${E:-}" ] && [ "$E" -gt "$((D + 8))" ]; then pass "알림의 +15초 단추"; else fail "알림의 +15초 단추가 안 먹음"; fi
adb shell input tap 225 969
sleep 3; N="$(notif)"; say "$N"
if echo "$N" | grep -q "id=1 .*단추=\['세트 완료'\]"; then pass "알림의 넘기기 단추"; else fail "알림의 넘기기 단추가 안 먹음"; fi
shot 6-shade-set
if tap "세트 완료"; then
  sleep 3; N="$(notif)"; say "$N"
  if echo "$N" | grep -q "휴식 .* 남음"; then pass "알림의 세트 완료 단추 (앱을 안 열고 세트 끝내기)"; else fail "알림의 세트 완료 단추가 안 먹음"; fi
else info "상태창에서 세트 완료 단추를 못 찾아 못 눌러 봄"; fi
adb shell cmd statusbar collapse
sleep 1

# 휴식이 저절로 끝날 때 알려 주는지: 화면을 끄고 기다린다
if [ -z "$(left)" ]; then
  adb shell am start -W -n "$PKG/.MainActivity" >/dev/null 2>&1; sleep 3
  tap "2세트 완료" || tap "1세트 완료" || true
  sleep 2
  adb shell input keyevent KEYCODE_HOME; sleep 1
fi
say "기다리기 전 남은 시간 $(left)초"
adb shell input keyevent KEYCODE_SLEEP
RANG=""
for i in $(seq 1 45); do
  N="$(notif)"
  if echo "$N" | grep -q "id=2 .*휴식 끝"; then RANG="$N"; break; fi
  sleep 2
done
if [ -n "$RANG" ]; then pass "화면이 꺼진 채로 휴식이 끝나면 알림이 옴"; say "$RANG"; else fail "휴식이 끝났는데 알림이 안 옴: $(notif)"; fi
adb shell input keyevent KEYCODE_WAKEUP
sleep 1
shot 7-rest-end
adb shell wm dismiss-keyguard || true
sleep 1
adb shell cmd statusbar expand-notifications; sleep 2; shot 8-shade-after; adb shell cmd statusbar collapse

adb shell am start -W -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 4
shot 9-back-in-app
say "다시 연 화면 글자: $(texts)"
if alive; then pass "끝까지 앱이 살아 있음"; else fail "도중에 앱이 꺼짐"; fi

adb logcat -d > "$OUT/logcat.txt" 2>/dev/null || true
if grep -q "FATAL EXCEPTION" "$OUT/logcat.txt"; then fail "앱 오류 기록 있음"; grep -A 25 "FATAL EXCEPTION" "$OUT/logcat.txt" | head -80 | tee -a "$SUM"; else pass "앱 오류 기록 없음"; fi
grep -E "chromium.*(Uncaught|Error)" "$OUT/logcat.txt" | head -20 | tee -a "$SUM" || true
say "점검 끝"
exit 0
