#!/usr/bin/env bash
# Packs the Flutter Linux bundle as an AppImage (x86_64 or aarch64, the build machine's architecture).
#   tools/desktop/appimage.sh <bundle dir> <out.AppImage>
# Run tools/desktop/linux_bundle_deps.py on the bundle first: it copies the non-base libraries into <bundle>/lib
# (GTK, GLib, GStreamer, Mesa, X11 and glibc come from the host, per the AppImage excludelist policy).
# Runs without FUSE too: APPIMAGE_EXTRACT_AND_RUN=1 ./x.AppImage  (or ./x.AppImage --appimage-extract-and-run).
set -euo pipefail
bundle="$(cd "${1:?bundle}" && pwd)"; out="${2:?out}"
here="$(cd "$(dirname "$0")" && pwd)"; root="$here/../.."
work="$(mktemp -d)"; app="$work/CrimsonNoir.AppDir"
mkdir -p "$app/usr/bin"
cp -a "$bundle"/. "$app/usr/bin/"
cp "$root/app/assets/brand/logo.png" "$app/crimson-noir.png"
cat > "$app/crimson-noir.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Crimson Noir
Comment=Japanese ⇄ Persian translator and learning app
Exec=crimson_noir
Icon=crimson-noir
Categories=Education;Languages;
Terminal=false
DESK
cat > "$app/AppRun" <<'RUN'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
exec "$here/usr/bin/crimson_noir" "$@"
RUN
chmod +x "$app/AppRun"
tool="$work/appimagetool"
arch="$(uname -m)"   # x86_64 | aarch64
curl -fL --retry 4 -o "$tool" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$arch.AppImage"
chmod +x "$tool"
ARCH=$arch APPIMAGE_EXTRACT_AND_RUN=1 "$tool" --no-appstream "$app" "$out"
ls -la "$out"
