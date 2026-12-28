#!/usr/bin/env bash
# Runs inside reactivecircus/android-emulator-runner (emulator already booted). APKs were built before the emulator
# started: build/perf/main-profile.apk (the app) and build/perf/tour-profile.apk (integration_test/perf_tour_test.dart).
# Output: $CN_PERF_DIR/{android.json, android_startup.json, android_tour.log}
set -uo pipefail
cd "$(dirname "$0")/../../app"
OUT="${CN_PERF_DIR:?}"; mkdir -p "$OUT"
PKG=com.crimsonnoir.app
ACT=com.crimsonnoir.crimson_noir.MainActivity
adb wait-for-device
adb shell getprop ro.build.version.release; adb shell getprop ro.product.cpu.abi
adb shell settings get global animator_duration_scale || true

# ---- cold start (5 launches of the plain profile app, process killed between) + memory after start-up
adb install -r build/perf/main-profile.apk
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
adb uninstall $PKG || true

# ---- the tour
adb logcat -c || true
export CN_PERF_OUT="$OUT/android.json"
# Output goes to a file, not through `| tee`: when timeout killed flutter drive, its adb/log children kept the pipe
# open and the step hung until the 120-minute job limit (both runs on 2026-12-28). -k: hard kill 30 s after TERM.
timeout -k 30s 45m flutter drive --profile -d emulator-5554 \
  --use-application-binary build/perf/tour-profile.apk \
  --driver test_driver/perf_driver.dart --target integration_test/perf_tour_test.dart > "$OUT/android_tour.log" 2>&1
rc=$?
tail -n 60 "$OUT/android_tour.log"
adb logcat -d | grep -E 'CN-PERF' > "$OUT/android_logcat_perf.txt" || true
echo "flutter drive exit $rc"
exit 0
