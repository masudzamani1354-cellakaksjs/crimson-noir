#!/usr/bin/env bash
# Runs inside reactivecircus/android-emulator-runner (emulator already booted). APKs were built before the emulator
# started: build/perf/main-profile.apk (the app) and build/perf/tour-profile.apk (integration_test/perf_tour_test.dart).
# Output: $CN_PERF_DIR/{android.json, android_startup.json, android_tour.log}
set -uo pipefail
cd "$(dirname "$0")/../../app"
OUT="${CN_PERF_DIR:?}"; mkdir -p "$OUT"
PKG=com.crimsonnoir.app
ACT=com.crimsonnoir.crimson_noir.MainActivity
timeout 300 adb wait-for-device
adb shell getprop ro.build.version.release; adb shell getprop ro.product.cpu.abi
adb shell settings get global animator_duration_scale || true

# ---- cold start (5 launches of the plain profile app, process killed between) + memory after start-up
timeout 300 adb install -r build/perf/main-profile.apk
adb shell am start -W -n $PKG/$ACT >/dev/null 2>&1; sleep 8; adb shell am force-stop $PKG   # first launch: one-time unpacks
starts=()
for i in 1 2 3 4 5; do
  adb shell am force-stop $PKG; sleep 3
  t=$(adb shell am start -W -n $PKG/$ACT | tr -d '\r' | awk -F': ' '/TotalTime/{print $2}')
  echo "cold start $i: ${t} ms"; starts+=("${t:-0}")
  sleep 6
done
mem=$(adb shell dumpsys meminfo $PKG | tr -d '\r' | awk '/TOTAL PSS:|TOTAL:/{print $3; exit}')
# Flutter's own "first frame" line from logcat of the last launch
ff=$(adb logcat -d | grep -E 'Displayed .*crimsonnoir' | tail -1 | tr -d '\r')
python3 - "$OUT/android_startup.json" "$mem" "$ff" "${starts[@]}" <<'PY'
import json, sys, statistics
out, mem, ff, *s = sys.argv[1:]
s = [int(x) for x in s if x.isdigit() and int(x) > 0]
json.dump({"cold_start_ms": s, "cold_start_median_ms": statistics.median(s) if s else None,
           "pss_after_start_kb": int(mem) if mem.isdigit() else None, "logcat_displayed": ff}, open(out, "w"), indent=2)
print(open(out).read())
PY
timeout 60 adb uninstall $PKG || true

# ---- the tour
timeout 20 adb logcat -c || true
# Watchers (2026-12-31: twice the emulator went "offline" ~4 min into the tour with no log left to tell an app
# crash / OOM from an emulator death): the full logcat (incl. the crash buffer) streams to a file, and every 15 s
# the host's free memory, the emulator's RSS and the app's PSS are written down.
adb logcat -v threadtime -b main,system,crash > "$OUT/android_logcat_full.txt" 2>&1 &
LOGCAT_PID=$!
(
  while true; do
    ts=$(date +%H:%M:%S)
    host=$(free -m | awk '/Mem:/{print "host_used_mb="$3" host_avail_mb="$7}')
    qemu=$(ps -C qemu-system-x86_64 -o rss= 2>/dev/null | awk '{s+=$1} END{print "qemu_rss_mb="int(s/1024)}')
    state=$(timeout 5 adb get-state 2>&1 | tr -d '\r')
    pss=$(timeout 10 adb shell dumpsys meminfo $PKG 2>/dev/null | tr -d '\r' | awk '/TOTAL PSS:|TOTAL:/{print "app_pss_kb="$3; exit}')
    echo "$ts $host $qemu adb=$state $pss" >> "$OUT/android_watch.txt"
    sleep 15
  done
) &
WATCH_PID=$!
export CN_PERF_OUT="$OUT/android.json"
# Output goes to a file, not through `| tee`: when timeout killed flutter drive, its adb/log children kept the pipe
# open and the step hung until the 120-minute job limit (both runs on 2026-12-28). -k: hard kill 30 s after TERM.
timeout -k 30s 45m flutter drive --profile -d emulator-5554 \
  --use-application-binary build/perf/tour-profile.apk \
  --driver test_driver/perf_driver.dart --target integration_test/perf_tour_test.dart > "$OUT/android_tour.log" 2>&1
rc=$?
tail -n 60 "$OUT/android_tour.log"
kill $WATCH_PID $LOGCAT_PID 2>/dev/null || true
# every adb call below is bounded: with the emulator gone, a bare `adb logcat -d` waited for the device until the
# 120-minute job limit (runs 52826278114, 52847363042)
state=$(timeout 10 adb get-state 2>&1 | tr -d '\r')
echo "adb state after the tour: $state"
grep -E 'CN-PERF' "$OUT/android_logcat_full.txt" > "$OUT/android_logcat_perf.txt" || true
{
  echo "adb state after tour: $state"
  echo "--- app process deaths / crashes in logcat"
  grep -E 'FATAL EXCEPTION|AndroidRuntime|Fatal signal|SIGSEGV|SIGABRT|lowmemorykiller|lmkd|Process com\.crimsonnoir\.app .*(died|has died)|ActivityManager: Killing .*crimsonnoir|am_kill|Out of memory|OutOfMemoryError|ANR in com\.crimsonnoir' "$OUT/android_logcat_full.txt" | tail -n 80
  echo "--- tour steps reached (last 8)"
  grep -E 'CN-PERF-STEP' "$OUT/android_logcat_full.txt" | tail -n 8
  echo "--- app log (last 25 flutter lines)"
  grep -E ' (I|W|E) flutter' "$OUT/android_logcat_full.txt" | tail -n 25
  echo "--- last 40 logcat lines"
  tail -n 40 "$OUT/android_logcat_full.txt"
  echo "--- host kernel (OOM killer)"
  sudo dmesg 2>/dev/null | grep -iE 'oom|killed process|out of memory' | tail -n 20
  echo "--- watcher (last 12)"
  tail -n 12 "$OUT/android_watch.txt" 2>/dev/null
} > "$OUT/android_diag.txt" 2>&1
cat "$OUT/android_diag.txt"
echo "flutter drive exit $rc"
exit 0
