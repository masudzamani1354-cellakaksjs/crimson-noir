#!/usr/bin/env bash
# Builds libmecari_capi.so (Google Mecari + the pymecari C ABI) for Android arm64-v8a with the Android NDK.
#
#   native/mecari/build_android.sh [out_dir]       (default: native/mecari/out)
#
# Needs: git, python3, bazelisk (or bazel 9), clang for host tools, ANDROID_NDK_HOME (r27+).
# Pins: native/mecari/PIN. The Bazel workspace and NDK toolchain wiring come from uMecari's
# native/mobile/build_mobile.sh, run here with the pymecari commit from PIN.
# Output: <out>/libmecari_capi.so (stripped), <out>/build_info.json, <out>/SHA256SUMS.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$here/out}"
pin="$here/PIN"
val() { sed -n "s/^$1=//p" "$pin"; }
work="${CN_MECARI_WORK:-$here/.work}"
um="$work/uMecari"

if [ "$(git -C "$um" rev-parse HEAD 2>/dev/null || true)" != "$(val umecari_commit)" ]; then
  rm -rf "$um"; mkdir -p "$um"
  git -C "$um" init -q
  git -C "$um" remote add origin "$(val umecari_repo)"
  git -C "$um" fetch -q --depth 1 origin "$(val umecari_commit)"
  git -C "$um" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
# Point uMecari's recipe at our pymecari / upstream pins.
cat > "$um/native/upstream/PYMECARI" <<PIN
repo=$(val pymecari_repo)
commit=$(val pymecari_commit)
upstream_commit=$(val upstream_commit)
PIN

# --extra_toolchains: the NDK C++ toolchain wins over any auto-configured host toolchain for the Android target
# (CI run 51930923065 produced a library that failed the AArch64 check below).
UMECARI_PYMECARI_SRC="$work/pymecari" UMECARI_MOBILE_WS="$work/ws-android" \
  bash "$um/native/mobile/build_mobile.sh" android-arm64 --extra_toolchains=@androidndk//:all

src="$um/build/native/android-arm64"
rm -rf "$out"; mkdir -p "$out"
cp "$src/libmecari_capi.so" "$src/build_info.json" "$out/"
(cd "$out" && sha256sum libmecari_capi.so > SHA256SUMS)

# Static checks: AArch64, 16 KB page alignment, the C ABI exported, no libc++_shared dependency.
bin="$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin | head -1)"
so="$out/libmecari_capi.so"
hdr="$("$bin/llvm-readelf" -h "$so")"   # captured first: no grep -q / pipefail race
grep -q 'Machine:.*AArch64' <<<"$hdr" || { echo "not AArch64:" >&2; echo "$hdr" >&2; file "$so" >&2 || true; cat "$out/build_info.json" >&2; exit 1; }
for a in $("$bin/llvm-readelf" -lW "$so" | awk '$1 == "LOAD" { print $NF }'); do
  [ $((a)) -ge 16384 ] || { echo "LOAD segment aligned below 16 KB: $a" >&2; exit 1; }
done
exports="$("$bin/llvm-nm" -D --defined-only "$so" | awk '{print $3}')"
for f in mecari_capi_abi_version mecari_capi_abi_minor_version mecari_engine_create_ex mecari_engine_destroy \
         mecari_engine_analyze mecari_engine_info_json mecari_free; do
  grep -qx "$f" <<<"$exports" || { echo "missing export $f" >&2; exit 1; }
done
if "$bin/llvm-readelf" -dW "$so" | grep NEEDED | grep -q 'c++_shared'; then echo "depends on libc++_shared" >&2; exit 1; fi
echo "exports:"; echo "$exports"
ls -la "$out"; cat "$out/build_info.json"
