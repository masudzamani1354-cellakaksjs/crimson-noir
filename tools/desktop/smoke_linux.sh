#!/usr/bin/env bash
# Smoke test of the packaged Linux app on one distribution (run as root inside that distribution's container).
#   tools/desktop/smoke_linux.sh <dir with crimson-noir-linux-<arch>.{AppImage,tar.gz}> <shots dir> <label>
# The workflow installs only what a desktop system has anyway (GTK 3, GStreamer base/good, Mesa software GL, fonts,
# CA certificates; build-desktop.yml smoke matrix) — NOT libsecret: the bundle must bring it. This script runs the AppImage (no FUSE in a container:
# APPIMAGE_EXTRACT_AND_RUN=1) on Xvfb with CN_SELFTEST: the app reaches Home, runs VOICEVOX and Mecari through its own
# services, walks pages and themes, and takes screenshots (lib/core/platform/selftest.dart). Also checks the tar.gz
# bundle's libraries resolve. Writes <shots>/RESULT-<label>.txt.
set -uo pipefail
dist="$(realpath "${1:?dist}")"; shots="$(realpath -m "${2:?shots}")"; label="${3:?label}"
mkdir -p "$shots"
res="$shots/RESULT-$label.txt"
log() { echo "$*" | tee -a "$res"; }
: > "$res"


. /etc/os-release 2>/dev/null || true
glibc="$(ldd --version 2>&1 | head -1 | grep -o '[0-9]\+\.[0-9]\+$')"
log "distro: ${PRETTY_NAME:-?} · glibc $glibc · $(uname -m)"
log "libsecret on the system: $(ls /usr/lib*/libsecret-1.so.0 /usr/lib/*/libsecret-1.so.0 2>/dev/null | head -1 || true)"

arch="$(uname -m)"; [[ $arch == x86_64 ]] && a=x64 || a=arm64
tgz="$dist/crimson-noir-linux-$a.tar.gz"; img="$dist/crimson-noir-linux-$a.AppImage"

# tar.gz: does every library resolve on this system?
work="$(mktemp -d)"
tar -xzf "$tgz" -C "$work"
b="$work/crimson-noir"
nf=""
for f in "$b/crimson_noir" "$b"/lib/*.so*; do
  m="$(ldd "$f" 2>&1 | grep -E 'not found|version .* not found' | grep -v libjvm | sed "s|^|$(basename "$f"): |")"
  [[ -n $m ]] && nf+="$m"$'\n'
done
if [[ -z $nf ]]; then log "tar.gz: every library resolves"; else log "tar.gz: UNRESOLVED (dlopen'ed engines only disable themselves):"; log "$nf"; fi

# the AppImage, as a user would start it, on Xvfb
Xvfb :99 -screen 0 1440x900x24 -nolisten tcp >/dev/null 2>&1 &
xpid=$!
export DISPLAY=:99 LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1
sleep 3
if command -v dbus-launch >/dev/null; then eval "$(dbus-launch --sh-syntax)"; fi
export HOME="$work/home"; mkdir -p "$HOME"
chmod +x "$img"
export APPIMAGE_EXTRACT_AND_RUN=1 CN_SELFTEST="$shots/selftest-$label.log" CN_SELFTEST_SHOTS="$shots/$label"
start=$(date +%s)
timeout 900 "$img" > "$shots/app-$label.log" 2>&1
rc=$?
log "app exit code $rc after $(( $(date +%s) - start )) s"
kill "$xpid" 2>/dev/null || true
grep 'CN-PROOF' "$shots/app-$label.log" | sed 's/^/  /' | tee -a "$res"
if ! grep -q 'CN-PROOF' "$shots/app-$label.log"; then
  log "no CN-PROOF lines; app output tail:"; tail -n 40 "$shots/app-$label.log" | tee -a "$res"
fi
home=$(grep -c 'home reached' "$shots/app-$label.log")
vv=$(grep -c 'voicevox tts ok' "$shots/app-$label.log")
mc=$(grep -c 'mecari shipped=true analysis=\[' "$shots/app-$label.log")
asr=$(grep -c 'tinyasr ok: version' "$shots/app-$label.log")
log "SUMMARY $label: glibc=$glibc home=$([[ $home -gt 0 ]] && echo ok || echo FAIL) voicevox=$([[ $vv -gt 0 ]] && echo ok || echo FAIL) mecari=$([[ $mc -gt 0 ]] && echo ok || echo FAIL) tinyasr=$([[ $asr -gt 0 ]] && echo ok || echo FAIL)"
ls -la "$shots/$label" 2>/dev/null | tee -a "$res"
[[ $home -gt 0 ]] || exit 1
# the Linux microphone's recognizer must load from the bundle on every distribution (glibc floor)
[[ $asr -gt 0 ]] || { log "tinyasr did not load from the bundle"; exit 1; }
