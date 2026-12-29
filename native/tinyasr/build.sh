#!/usr/bin/env bash
# Builds libtinyasr.so (Linux x64 / arm64, for the machine it runs on) from the source pinned in native/tinyasr/PIN.
#
#   native/tinyasr/build.sh <out-dir>
#
# The crate declares rlib + staticlib; `cargo rustc --crate-type cdylib` makes the shared library directly, so rustc
# links Rust's std (and its unwinder: libgcc_s) itself and exports every C-API function (feature c-api). glibc floor
# = the build system's (CI builds inside the same Ubuntu 20.04 / 22.04 container as the app). Needs curl, git, a C
# toolchain (cc for the final link); installs a minimal Rust toolchain when cargo is missing.
# CN_TINYASR_SRC: where to clone (default: .tinyasr-src next to the output).
set -euo pipefail
out="${1:?out dir}"
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1090
source <(grep -E '^[a-z_]+=' "$here/PIN")
mkdir -p "$out"; out="$(cd "$out" && pwd)"
src="${CN_TINYASR_SRC:-$out/../.tinyasr-src}"
if ! command -v cargo >/dev/null; then
  [[ -s "$HOME/.cargo/env" ]] || curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable
  # shellcheck disable=SC1091
  source "$HOME/.cargo/env"
fi
cargo --version
if [[ ! -d "$src/.git" ]]; then
  rm -rf "$src"; git clone -q "$tinyasr_repo" "$src"
fi
git -C "$src" fetch -q origin "$tinyasr_commit" 2>/dev/null || true
git -C "$src" checkout -q "$tinyasr_commit"
(cd "$src" && cargo rustc --release --lib --features c-api --crate-type cdylib)
so="$src/target/release/libtinyasr.so"
[[ -s "$so" ]] || { echo "::error::libtinyasr.so was not built" >&2; exit 1; }
cp "$so" "$out/libtinyasr.so"
strip --strip-unneeded "$out/libtinyasr.so" 2>/dev/null || true
# the C API must be exported (tinyasr_ffi.dart looks these up)
for s in tinyasr_version tinyasr_load_file tinyasr_session_new tinyasr_session_push tinyasr_session_finish tinyasr_file_new tinyasr_file_next; do
  nm -D --defined-only "$out/libtinyasr.so" | grep -qw "$s" || { echo "::error::libtinyasr.so does not export $s" >&2; exit 1; }
done
echo "tinyasr ${tinyasr_commit:0:12} (Apache-2.0) · $(uname -m) · $(ldd --version 2>&1 | head -1)"
ls -la "$out/libtinyasr.so"
objdump -T "$out/libtinyasr.so" 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1 | sed 's/^/glibc floor: /' || true
