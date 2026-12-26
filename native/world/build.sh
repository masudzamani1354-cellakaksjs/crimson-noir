#!/usr/bin/env bash
# Builds libcn_world.so (WORLD + cn_world_morph.cpp).
#   native/world/build.sh android <out_dir>   (Android arm64-v8a, API 24, needs ANDROID_NDK_HOME)
#   native/world/build.sh host <out_dir>      (this machine, for tests: test/world_morph_test.dart)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
target="${1:?android|host}"; out="${2:?out dir}"
val() { sed -n "s/^$1=//p" "$here/PIN"; }
src="${CN_WORLD_SRC:-$here/.work/World}"
if [ "$(git -C "$src" rev-parse HEAD 2>/dev/null || true)" != "$(val world_commit)" ]; then
  rm -rf "$src"; mkdir -p "$src"
  git -C "$src" init -q; git -C "$src" remote add origin "$(val world_repo)"
  git -C "$src" fetch -q --depth 1 origin "$(val world_commit)"; git -C "$src" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
files=("$src"/src/{cheaptrick,common,d4c,dio,fft,harvest,matlabfunctions,stonemask,synthesis}.cpp "$here/cn_world_morph.cpp")
flags=(-O2 -fPIC -shared -std=c++11 -I"$src/src" -fvisibility=hidden -Wl,--gc-sections)
mkdir -p "$out"
case "$target" in
  android)
    cxx="$(ls -d "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin | head -1)/aarch64-linux-android24-clang++"
    "$cxx" "${flags[@]}" -static-libstdc++ -Wl,-z,max-page-size=16384 -Wl,-soname,libcn_world.so -o "$out/libcn_world.so" "${files[@]}"
    "$(dirname "$cxx")/llvm-strip" --strip-unneeded "$out/libcn_world.so" ;;
  host)
    "${CXX:-g++}" "${flags[@]}" -o "$out/libcn_world.so" "${files[@]}" ;;
  *) echo "unknown target $target" >&2; exit 2 ;;
esac
cp "$src/LICENSE.txt" "$out/WORLD-LICENSE.txt"
ls -la "$out"
