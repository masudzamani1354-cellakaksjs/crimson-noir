// Desktop (Windows / Linux) support in one place, so the shared code only asks small questions:
//   isDesktop                 — Windows, Linux (or macOS)
//   NativeLibs.path('x')      — where a bundled native library sits:
//                                 Android  libx.so      (APK native lib dir, found by name)
//                                 Linux    <exe dir>/lib/libx.so   (Flutter bundle; linux/CMakeLists.txt installs it)
//                                 Windows  <exe dir>\x.dll         (windows/CMakeLists.txt installs it)
//   DesktopPlatform.init()    — SQLite through sqflite_common_ffi (sqflite itself has no desktop plugin), with the
//                                database in the app-support folder instead of the working directory.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sq;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as sqffi;

bool get isDesktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// True on the platforms whose builds carry the native engines (VOICEVOX, Mecari, WORLD) when CI added them.
bool get nativeEnginesPlatform => !kIsWeb && (Platform.isAndroid || Platform.isLinux || Platform.isWindows);

class NativeLibs {
  NativeLibs._();

  /// Full path (desktop) or bare file name (Android) of the bundled library [base] (e.g. 'voicevox_core').
  static String path(String base) {
    if (kIsWeb) return base;
    if (Platform.isWindows) return p.join(p.dirname(Platform.resolvedExecutable), '$base.dll');
    if (Platform.isLinux) return p.join(p.dirname(Platform.resolvedExecutable), 'lib', 'lib$base.so');
    if (Platform.isMacOS) return p.join(p.dirname(p.dirname(Platform.resolvedExecutable)), 'Frameworks', 'lib$base.dylib');
    return 'lib$base.so';
  }
}

class DesktopPlatform {
  DesktopPlatform._();
  static bool _done = false;

  /// Call once before the database opens (main()).
  static void init() {
    if (_done || !isDesktop) return;
    _done = true;
    sqffi.sqfliteFfiInit();
    sq.databaseFactory = sqffi.databaseFactoryFfi;
  }

  /// Folder for sqflite databases on desktop (null on phones: sqflite's own default is right there).
  static Future<String?> databasesDir() async {
    if (!isDesktop) return null;
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'databases'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  /// Folder for a native engine's data ([name], e.g. 'voicevox'): <app support>/<name>. On Windows, when that path has
  /// non-ASCII characters (a Persian user name), %ProgramData%\CrimsonNoir\<name> is used instead, because the
  /// Open JTalk dictionary inside VOICEVOX opens files with the ANSI code page.
  static Future<String> engineDataDir(String name) async {
    final base = p.join((await getApplicationSupportDirectory()).path, name);
    if (kIsWeb || !Platform.isWindows || base.codeUnits.every((c) => c < 128)) return base;
    final pd = Platform.environment['ProgramData'] ?? r'C:\ProgramData';
    final alt = p.join(pd, 'CrimsonNoir', name);
    try {
      Directory(alt).createSync(recursive: true);
      return alt;
    } catch (_) {
      return base;
    }
  }
}
