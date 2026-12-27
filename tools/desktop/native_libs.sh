#!/usr/bin/env bash
# Native engines for the desktop builds (used by .github/workflows/build-desktop.yml).
#
#   tools/desktop/native_libs.sh linux   app/linux/native_libs   [x64|arm64]
#   tools/desktop/native_libs.sh windows app/windows/native_libs [x64|arm64]
#
# Architectures (2026-12-27): linux x64 + arm64 and windows x64 get every engine. windows arm64 has NO VOICEVOX
# (voicevox_core 0.17.1 and VOICEVOX's ONNX Runtime 1.17.3 publish no windows-arm64 build) and NO Mecari (uMecari
# v0.1.0-preview.2 has no windows-arm64 library): that build is "online voices only" (no engine markers are
# written, so the app reports those engines as not part of the build); WORLD and libopus are built from source.
# CN_VVCORE_LIB=<path to libvoicevox_core.so>: use this VOICEVOX CORE 0.17.1 build (compiled from the 0.17.1 source
# on an older Linux, tools/desktop/vvcore_build.sh) instead of the release archive's, for a lower glibc floor.
#
# Puts into <out>:
#   VOICEVOX CORE 0.17.1 C API + VOICEVOX's ONNX Runtime 1.17.3 (official release archives, SHA-256 pinned)
#       linux:   libvoicevox_core.so, libvoicevox_onnxruntime.so      windows: voicevox_core.dll, voicevox_onnxruntime.dll
#   Mecari C ABI v1 (uMecari v0.1.0-preview.2 prebuilt desktop library; ABI v1 base calls, which mecari_ffi.dart uses when create_ex/analyze are absent;
#       SHA-256 from that release's SHA256SUMS)          linux: libmecari_capi.so    windows: mecari_capi.dll
#   WORLD style blend (built here from native/world with CMake; WORLD commit pinned in native/world/PIN)
#                                                         linux: libcn_world.so       windows: cn_world.dll
#   libopus 1.5.2 (Windows only: decodes the bundled Ogg Opus clips; built here with CMake)   windows: opus.dll
# and writes the app's markers (assets/voicevox/engine.txt, assets/voicevox/world.txt, assets/mecari/engine.txt),
# which is how the app knows the engines are part of this build. A failing WORLD/opus build is reported and skipped.
set -euo pipefail
os="${1:?linux|windows}"; out="${2:?out dir}"; arch="${3:-x64}"
[[ $arch == x64 || $arch == arm64 ]] || { echo "arch x64|arm64" >&2; exit 2; }
# Visual Studio generator: build for the target architecture (WORLD, libopus)
if [[ $os == windows ]]; then if [[ $arch == arm64 ]]; then export CMAKE_GENERATOR_PLATFORM=ARM64; else export CMAKE_GENERATOR_PLATFORM=x64; fi; fi
root="$(cd "$(dirname "$0")/../.." && pwd)"
cache="${CN_NATIVE_CACHE:-$root/.desktop-cache}"
mkdir -p "$out" "$cache"
out="$(cd "$out" && pwd)"
VV_CORE=0.17.1; VV_ORT=1.17.3; UMECARI=v0.1.0-preview.2; OPUS=1.5.2

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
unz() { # zip dir   (Git Bash on the Windows runner has no unzip; 7-Zip is there)
  mkdir -p "$2"
  if command -v unzip >/dev/null; then unzip -o -q "$1" -d "$2"
  elif command -v 7z >/dev/null; then 7z x -y -bd -o"$2" "$1" >/dev/null
  else python -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$1" "$2"; fi
}
get() { # url file sha256
  local f="$cache/$2"
  if [[ ! -s "$f" || "$(sha "$f")" != "$3" ]]; then
    curl -fL --retry 4 --retry-delay 5 -o "$f.part" "$1"
    mv -f "$f.part" "$f"
  fi
  [[ "$(sha "$f")" == "$3" ]] || { echo "::error::SHA-256 mismatch for $2" >&2; exit 1; }
}

vv=1; mec=1
case "$os-$arch" in
  linux-arm64)
    get "https://github.com/VOICEVOX/voicevox_core/releases/download/$VV_CORE/voicevox_core-linux-arm64-$VV_CORE.zip" vv-core.zip \
        3a5e9876df26fdece0ddb8de9be09f438b4c884dfd0b58d248b27c91e0e6c807
    get "https://github.com/VOICEVOX/onnxruntime-builder/releases/download/voicevox_onnxruntime-$VV_ORT/voicevox_onnxruntime-linux-arm64-$VV_ORT.tgz" vv-ort.tgz \
        276eedc007b694324f59bc35c2cf9041724eb786608437a649f096edea3943a9
    get "https://github.com/ayutaz/uMecari/releases/download/$UMECARI/umecari-native-linux-aarch64-$UMECARI.zip" mecari.zip \
        8b019e95e3aae0901c6b6ee7ce441f09802e5ccdbd56ba599712a8076684c9ce
    ;;
  windows-arm64)
    vv=0; mec=0
    echo "::warning::windows arm64: no VOICEVOX CORE / VOICEVOX ONNX Runtime / uMecari build exists for windows-arm64 -> online voices only, no on-device readings"
    get "https://downloads.xiph.org/releases/opus/opus-$OPUS.tar.gz" opus.tar.gz \
        65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1
    ;;
  linux-x64)
    get "https://github.com/VOICEVOX/voicevox_core/releases/download/$VV_CORE/voicevox_core-linux-x64-$VV_CORE.zip" vv-core.zip \
        844b49ce48040ecd85c8b2baaf75f77855277a0f92f6e87ea7ec45c820943323
    get "https://github.com/VOICEVOX/onnxruntime-builder/releases/download/voicevox_onnxruntime-$VV_ORT/voicevox_onnxruntime-linux-x64-$VV_ORT.tgz" vv-ort.tgz \
        72b5287fdd48dc833a9929f6e9e3826e793b54ce1202181be93f63823a222f58
    get "https://github.com/ayutaz/uMecari/releases/download/$UMECARI/umecari-native-linux-x86_64-$UMECARI.zip" mecari.zip \
        30841ceffce3b7b9d297bf645ba6f965e521eb4a00e066e499c2b0f28b8049d6
    ;;
  windows-x64)
    get "https://github.com/VOICEVOX/voicevox_core/releases/download/$VV_CORE/voicevox_core-windows-x64-$VV_CORE.zip" vv-core.zip \
        7e6a4f6d39c0a083e694a9191289df3b09725abfa676027228a72c01a2ae565b
    get "https://github.com/VOICEVOX/onnxruntime-builder/releases/download/voicevox_onnxruntime-$VV_ORT/voicevox_onnxruntime-win-x64-$VV_ORT.tgz" vv-ort.tgz \
        32b07e7c6c59030434b54eb0255912510942faf193c7a14e0e1a168db5796265
    get "https://github.com/ayutaz/uMecari/releases/download/$UMECARI/umecari-native-windows-x64-$UMECARI.zip" mecari.zip \
        b9ded6cd4fc8ca914b968af41a0c0bf4ef560a8be83fce5123f5267cd4512e9b
    get "https://downloads.xiph.org/releases/opus/opus-$OPUS.tar.gz" opus.tar.gz \
        65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1
    ;;
  *) echo "unknown os/arch $os $arch" >&2; exit 2 ;;
esac

x="$cache/x-$os-$arch"; rm -rf "$x"; mkdir -p "$x" "$out/licenses"
if [[ $vv == 1 ]]; then
unz "$cache/vv-core.zip" "$x/core"
tar -xzf "$cache/vv-ort.tgz" -C "$x"
unz "$cache/mecari.zip" "$x/mecari"
if [[ $os == linux ]]; then
  if [[ -n "${CN_VVCORE_LIB:-}" && -s "${CN_VVCORE_LIB:-}" ]]; then
    echo "VOICEVOX CORE: using $CN_VVCORE_LIB (built from the $VV_CORE source; release archive's headers/licence kept)"
    cp "$CN_VVCORE_LIB" "$out/libvoicevox_core.so"
  else
    cp "$(find "$x/core" -name libvoicevox_core.so | head -1)" "$out/libvoicevox_core.so"
  fi
  cp "$(find "$x" -name 'libvoicevox_onnxruntime.so.*' -type f | head -1)" "$out/libvoicevox_onnxruntime.so"
  cp "$x/mecari/libmecari_capi.so" "$out/libmecari_capi.so"
  (cd "$x/mecari" && sha256sum -c SHA256SUMS)
else
  cp "$(find "$x/core" -name voicevox_core.dll | head -1)" "$out/voicevox_core.dll"
  cp "$(find "$x" -name voicevox_onnxruntime.dll | head -1)" "$out/voicevox_onnxruntime.dll"
  cp "$x/mecari/mecari_capi.dll" "$out/mecari_capi.dll"
  (cd "$x/mecari" && sha256sum -c SHA256SUMS)
fi
cp "$(find "$x/core" -name LICENSE | head -1)" "$out/licenses/VOICEVOX_CORE-LICENSE.txt" || true
cp "$(find "$x" -name TERMS.txt | head -1)" "$out/licenses/VOICEVOX_ONNXRUNTIME-TERMS.txt" || true
cp "$x/mecari/build_info.json" "$out/licenses/mecari_build_info.json"
fi

# WORLD (style blend)
world_ok=0
W="$cache/World"
wc="$(sed -n 's/^world_commit=//p' "$root/native/world/PIN")"
if [[ "$(git -C "$W" rev-parse HEAD 2>/dev/null || true)" != "$wc" ]]; then
  rm -rf "$W"; git init -q "$W"; git -C "$W" remote add origin "$(sed -n 's/^world_repo=//p' "$root/native/world/PIN")"
  git -C "$W" fetch -q --depth 1 origin "$wc"; git -C "$W" -c advice.detachedHead=false checkout -q FETCH_HEAD
fi
if cmake -S "$root/native/world" -B "$x/world-build" -DCN_WORLD_SRC="$W" -DCMAKE_BUILD_TYPE=Release \
   && cmake --build "$x/world-build" --config Release; then
  f="$(find "$x/world-build" \( -name 'cn_world.dll' -o -name 'libcn_world.so' \) -type f | head -1)"
  if [[ -n "$f" ]]; then cp "$f" "$out/"; cp "$W/LICENSE.txt" "$out/licenses/WORLD-LICENSE.txt"; world_ok=1; fi
fi
[[ $world_ok == 1 ]] || echo "::warning::WORLD library not built; this desktop build has no style blend (the picker hides it)."

# libopus (Windows: Ogg Opus clips → WAV, lib/audio/dsp/ogg_opus.dart)
if [[ $os == windows ]]; then
  tar -xzf "$cache/opus.tar.gz" -C "$x"
  cmake -S "$x/opus-$OPUS" -B "$x/opus-build" -DBUILD_SHARED_LIBS=ON -DOPUS_BUILD_PROGRAMS=OFF -DOPUS_BUILD_TESTING=OFF \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded -DCMAKE_POLICY_DEFAULT_CMP0091=NEW
  cmake --build "$x/opus-build" --config Release
  cp "$(find "$x/opus-build" -name 'opus.dll' -type f | head -1)" "$out/opus.dll"
  cp "$x/opus-$OPUS/COPYING" "$out/licenses/OPUS-COPYING.txt"
fi

# markers the app reads (assets/…)
A="$root/app/assets"; mkdir -p "$A/voicevox" "$A/mecari"
if [[ $vv == 1 ]]; then
  vvsrc="official release archive"; [[ -n "${CN_VVCORE_LIB:-}" && -s "${CN_VVCORE_LIB:-}" ]] && vvsrc="built from the $VV_CORE source"
  echo "voicevox_core $VV_CORE ($vvsrc) · onnxruntime $VV_ORT · $os-$arch (dictionary + models download in the app)" > "$A/voicevox/engine.txt"
else
  rm -f "$A/voicevox/engine.txt"
fi
if [[ $mec == 1 ]]; then
  if [[ $os == linux ]]; then m="$out/libmecari_capi.so"; else m="$out/mecari_capi.dll"; fi
  echo "Google Mecari (uMecari $UMECARI prebuilt, $os-$arch, sha256 $(sha "$m")) · model downloads in the app" > "$A/mecari/engine.txt"
else
  rm -f "$A/mecari/engine.txt"
fi
if [[ $world_ok == 1 ]]; then
  wf="$(ls "$out"/*cn_world* | head -1)"
  echo "WORLD vocoder ($(basename "$wf"), $os-$arch, sha256 $(sha "$wf"), modified BSD: WORLD-LICENSE.txt)" > "$A/voicevox/world.txt"
  cp "$W/LICENSE.txt" "$A/voicevox/WORLD-LICENSE.txt"
else
  rm -f "$A/voicevox/world.txt"
fi
echo "native libs ($os):"; ls -la "$out"
(cd "$out" && for f in *.so *.dll; do [[ -f $f ]] && echo "$(sha "$f")  $f"; done) || true
