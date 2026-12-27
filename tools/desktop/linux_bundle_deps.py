#!/usr/bin/env python3
"""Makes the Flutter Linux bundle portable across distributions, and reports its glibc floor.

    python3 tools/desktop/linux_bundle_deps.py <bundle dir> [report.txt]

Policy (AppImage best practice, https://github.com/AppImageCommunity/pkg2appimage/blob/master/excludelist, plus the
usual rule for GTK apps): libraries that every desktop Linux has, and that must match the running system, come from
the host and are NOT bundled — glibc and its parts, libstdc++/libgcc_s, OpenGL/EGL/Mesa/DRM, X11/xcb/Wayland,
fontconfig/freetype/harfbuzz, GTK 3 / GDK / GLib / Pango / Cairo / ATK (their modules, themes and input methods live
on the host), GStreamer (its plugins live on the host) and PulseAudio/ALSA. Everything else a bundled binary links
(e.g. libsecret for flutter_secure_storage) is copied into <bundle>/lib, and the binaries that need it get the RUNPATH
$ORIGIN (Flutter's own exe already has $ORIGIN/lib). Libraries loaded later through dlopen by the app (VOICEVOX,
ONNX Runtime, Mecari, WORLD, sherpa-onnx, SQLite) are in <bundle>/lib already.

The report lists, per ELF file, the newest GLIBC_ / GLIBCXX_ symbol version it needs: the bundle runs on a system whose
glibc is at least the highest of the files the app always loads (exe + libflutter_linux_gtk + plugins), and each
on-device engine works where its own floor is met (it is dlopen'ed, so a missing symbol only disables that engine).
"""
import os
import re
import shutil
import subprocess
import sys

HOST = re.compile(
    r'^(ld-linux.*|linux-vdso.*|libc|libm|libdl|libpthread|librt|libutil|libresolv|libnsl|libanl|libmvec|libcrypt|'
    r'libstdc\+\+|libgcc_s|libatomic|'
    r'libGL|libEGL|libGLX|libGLdispatch|libOpenGL|libGLESv2|libgbm|libdrm.*|libwayland-.*|libX.*|libxcb.*|libxkbcommon.*|'
    r'libxshmfence|libfontconfig|libfreetype|libharfbuzz.*|libfribidi|libexpat|libz|libgraphite2|libbrotli.*|libpng16|'
    r'libjpeg|libtiff|libwebp.*|libsharpyuv|libdeflate|libjbig|libLerc|libbz2|liblzma|liblz4|libzstd|'
    r'libgtk-3|libgdk-3|libgdk_pixbuf-2\.0|libpango.*|libcairo.*|libatk.*|libatspi|libepoxy|libpixman-1|libthai|libdatrie|'
    r'libglib-2\.0|libgobject-2\.0|libgio-2\.0|libgmodule-2\.0|libgthread-2\.0|libffi|libpcre.*|libmount|libblkid|libuuid|'
    r'libselinux|libsystemd|libudev|libcap|libdbus-1|libgcrypt|libgpg-error|libmd|libbsd|libXau|libXdmcp|libcloudproviders|'
    r'libgst.*|liborc-0\.4|libpulse.*|libasound|libunwind|libdw|libelf|'
    r'libjvm)\.so.*$')


def is_elf(path):
    try:
        with open(path, 'rb') as f:
            return f.read(4) == b'\x7fELF'
    except OSError:
        return False


def ldd(path):
    out = subprocess.run(['ldd', path], capture_output=True, text=True).stdout
    deps = {}
    for line in out.splitlines():
        m = re.match(r'\s*(\S+)\s+=>\s+(\S+)', line)
        if m:
            deps[m.group(1)] = m.group(2)
    return deps


def needed_and_runpath(path):
    out = subprocess.run(['objdump', '-p', path], capture_output=True, text=True).stdout
    needed = re.findall(r'^\s*NEEDED\s+(\S+)', out, re.M)
    rp = re.findall(r'^\s*(?:RUNPATH|RPATH)\s+(\S+)', out, re.M)
    return needed, (rp[0] if rp else '')


def versions(path):
    out = subprocess.run(['objdump', '-T', path], capture_output=True, text=True).stdout
    def mx(prefix):
        vs = {tuple(int(x) for x in v.split('.')) for v in re.findall(prefix + r'_([0-9][0-9.]*[0-9])', out)}
        return '.'.join(map(str, max(vs))) if vs else '-'
    return mx('GLIBC'), mx('GLIBCXX')


def main():
    bundle = os.path.abspath(sys.argv[1])
    report = sys.argv[2] if len(sys.argv) > 2 else None
    lib = os.path.join(bundle, 'lib')
    exe = [os.path.join(bundle, f) for f in os.listdir(bundle) if is_elf(os.path.join(bundle, f))]
    copied = []
    for _ in range(4):  # copied libraries may need more libraries
        files = exe + [os.path.join(lib, f) for f in sorted(os.listdir(lib)) if is_elf(os.path.join(lib, f))]
        inside = set(os.listdir(lib))
        added = False
        for f in files:
            needed, _ = needed_and_runpath(f)
            paths = ldd(f)
            for n in needed:
                if n in inside or HOST.match(n):
                    continue
                src = paths.get(n)
                if not src or src == 'not' or not os.path.exists(src):
                    print(f'!! {os.path.basename(f)} needs {n}: not found on the build system')
                    continue
                shutil.copy2(os.path.realpath(src), os.path.join(lib, n))
                os.chmod(os.path.join(lib, n), 0o755)
                copied.append(n)
                inside.add(n)
                added = True
        if not added:
            break
    # RUNPATH $ORIGIN for every library in lib/ that links one of the copied ones, and for plugin libraries whose
    # RUNPATH still points into the build machine's source tree
    patched = []
    for f in sorted(os.listdir(lib)):
        p = os.path.join(lib, f)
        if not is_elf(p):
            continue
        needed, rp = needed_and_runpath(p)
        if any(n in copied for n in needed) or '/ephemeral' in rp or ('/home/' in rp or '/__w/' in rp or '/usr/lib/jvm' in rp):
            subprocess.run(['patchelf', '--set-rpath', '$ORIGIN', p], check=True)
            patched.append(f)
    lines = ['bundled from the build system: ' + (', '.join(sorted(set(copied))) or 'nothing'),
             'RUNPATH set to $ORIGIN: ' + (', '.join(patched) or 'nothing'), '',
             f'{"file":48} {"GLIBC":>7} {"GLIBCXX":>8}']
    always = []
    for f in exe + [os.path.join(lib, x) for x in sorted(os.listdir(lib)) if is_elf(os.path.join(lib, x))]:
        g, gx = versions(f)
        name = os.path.relpath(f, bundle)
        lines.append(f'{name:48} {g:>7} {gx:>8}')
        if f in exe or re.search(r'flutter_linux_gtk|_plugin\.so|libsecret|libapp|libsqlite3', f) or os.path.basename(f) in copied:
            if g != '-':
                always.append((tuple(int(x) for x in g.split('.')), name))
    floor = max(always)
    lines += ['', f'glibc floor of what always loads (exe + Flutter + plugins + bundled libs): {".".join(map(str, floor[0]))} ({floor[1]})']
    missing = []
    for f in exe + [os.path.join(lib, x) for x in sorted(os.listdir(lib)) if is_elf(os.path.join(lib, x))]:
        for line in subprocess.run(['ldd', f], capture_output=True, text=True).stdout.splitlines():
            if 'not found' in line and 'libjvm' not in line:
                missing.append(f'{os.path.relpath(f, bundle)}: {line.strip()}')
    lines += ['unresolved on the build system: ' + ('; '.join(missing) or 'none')]
    text = '\n'.join(lines)
    print(text)
    if report:
        with open(report, 'w') as fh:
            fh.write(text + '\n')
    if missing:
        sys.exit(1)


if __name__ == '__main__':
    main()
