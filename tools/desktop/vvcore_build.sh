#!/usr/bin/env bash
# VOICEVOX CORE 0.17.1 C API (libvoicevox_core.so) compiled from its own 0.17.1 source on THIS machine.
#   tools/desktop/vvcore_build.sh <out .so>
# Why: the official linux-x64 / linux-arm64 release library is built on Ubuntu 22.04 and needs glibc 2.34 + GLIBCXX
# 3.4.29; built in the Ubuntu 20.04 container of build-desktop it needs only that system's glibc 2.31, so on-device
# VOICEVOX also works on Ubuntu 20.04 / Debian 11 / RHEL 9-era systems. Same source tag, same features and profile as
# VOICEVOX's own CI (.github/workflows/build.yml: `cargo build -p voicevox_core_c_api --features load-onnxruntime
# --profile c-api`, version set to 0.17.1), so the C ABI is the one the app's bindings (voicevox_ffi.dart) use; it
# still loads VOICEVOX's ONNX Runtime 1.17.3 (libvoicevox_onnxruntime.so) at run time.
set -euo pipefail
out="$(realpath -m "${1:?out .so}")"
TAG=0.17.1
src="${CN_VVCORE_SRC:-$HOME/vvcore-src}"
if [[ ! -d "$src/.git" ]]; then
  git clone -q --depth 1 -b "$TAG" https://github.com/VOICEVOX/voicevox_core.git "$src"
fi
git -C "$src" describe --tags --exact-match
if ! command -v cargo >/dev/null; then
  curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none
fi
# shellcheck disable=SC1091
source "$HOME/.cargo/env"
cd "$src"
rustup show active-toolchain || rustup toolchain install "$(cat rust-toolchain)" --profile minimal
# the repository says 0.0.0; VOICEVOX's release CI sets the real version (cargo set-version) before building
sed -i '/^\[workspace.package\]/,/^\[/ s/^version = "0.0.0"/version = "'"$TAG"'"/' Cargo.toml
grep -A2 '^\[workspace.package\]' Cargo.toml
VVCORE_BUILD_DOWNLOAD_AND_COPY_ORT=0 cargo build -p voicevox_core_c_api --features load-onnxruntime --profile c-api
f="$(find target -path '*c-api*' -name libvoicevox_core.so -print -quit)"
mkdir -p "$(dirname "$out")"
cp "$f" "$out"
ls -la "$out"; sha256sum "$out"
objdump -T "$out" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1
