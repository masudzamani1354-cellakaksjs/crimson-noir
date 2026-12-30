// In-app updater («به‌روزرسانی برنامه» / 「アプリの更新」).
// On every launch (while the opening animation plays) the app asks the server GET /v1/app/latest. On Android, when
// the Release `latest` has a higher build number than this APK (CI bakes the run number in as CN_BUILD; it is also the
// versionCode base, so every main build is newer), a full-screen update card blocks the app until the update is
// installed (the user asked for this). The APK is downloaded through the Worker (/v1/app/apk/<abi>, GitHub does not
// open from Iran) with resume, checked against its SHA-256, then handed to Android's package installer (same signing
// key → installs over this one, data kept). No internet / server down / anything unexpected → the app opens normally
// and asks again next launch. Desktop: the card offers the Worker download link and can be put off.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/mode/app_side.dart';
import '../../core/notify/section_notify.dart';

/// Run number of the build workflow that made this app (0 = local / branch build: no update check on Android).
const int kAppBuild = int.fromEnvironment('CN_BUILD');

/// Commit this app was built from (desktop compares it; empty = local build).
const String kAppCommit = String.fromEnvironment('CN_COMMIT');

/// Server used when the user has not set one yet.
const String kDefaultServer = 'https://crimson-noir-api.crimson-noir.workers.dev';

class UpdateFile {
  const UpdateFile({required this.key, required this.name, required this.size, required this.sha256, required this.path});
  final String key, name, path;
  final int size;
  final String? sha256;

  static UpdateFile? fromJson(String key, Object? j) {
    if (j is! Map) return null;
    final name = j['name'], path = j['path'];
    if (name is! String || path is! String) return null;
    final sha = j['sha256'];
    final size = j['size'];
    return UpdateFile(key: key, name: name, path: path, size: size is num ? size.toInt() : 0, sha256: sha is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null);
  }
}

class UpdateInfo {
  const UpdateInfo({this.build, this.version, this.commit, this.changelogFa = const [], this.changelogJa = const [], this.apks = const {}, this.desktop = const {}});
  final int? build;
  final String? version, commit;
  final List<String> changelogFa, changelogJa;
  final Map<String, UpdateFile> apks, desktop;

  static UpdateInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    List<String> strs(Object? v) => v is List ? [for (final x in v) if (x is String && x.trim().isNotEmpty) x] : const [];
    Map<String, UpdateFile> files(Object? v) {
      if (v is! Map) return const {};
      final out = <String, UpdateFile>{};
      v.forEach((k, f) {
        final u = UpdateFile.fromJson('$k', f);
        if (u != null) out['$k'] = u;
      });
      return out;
    }

    final b = j['build'];
    return UpdateInfo(
      build: b is num ? b.toInt() : null,
      version: j['version'] is String ? j['version'] as String : null,
      commit: j['commit'] is String ? j['commit'] as String : null,
      changelogFa: strs(j['changelog_fa']),
      changelogJa: strs(j['changelog_ja']),
      apks: files(j['apks']),
      desktop: files(j['desktop']),
    );
  }
}

/// True when the Release build is newer than this app's build. Unknown builds (0 / null) never count as newer, so
/// a local or branch build is never locked out.
bool isNewerBuild(int? latest, int current) => current > 0 && latest != null && latest > current;

/// The APK to download for this phone: its first supported ABI the Release has (with a checksum), else universal.
UpdateFile? pickApk(UpdateInfo info, List<String> abis) {
  for (final a in [...abis, 'universal']) {
    final f = info.apks[a];
    if (f != null && f.sha256 != null) return f;
  }
  return null;
}

/// The desktop file for this computer (installer first), or null.
UpdateFile? pickDesktop(UpdateInfo info, {required String os, required bool arm}) {
  final arch = arm ? 'arm64' : 'x64';
  final names = os == 'windows'
      ? ['crimson-noir-windows-$arch-setup.exe', 'crimson-noir-windows-$arch.zip']
      : ['crimson-noir-linux-$arch.AppImage', 'crimson-noir-linux-$arch.tar.gz'];
  for (final n in names) {
    final f = info.desktop[n];
    if (f != null) return f;
  }
  return null;
}

/// What the launch check decided.
class UpdateOffer {
  const UpdateOffer({required this.info, required this.file, required this.server, required this.blocking});
  final UpdateInfo info;
  final UpdateFile file;
  final String server;

  /// Android: the app cannot be used until updated. Desktop: can be put off.
  final bool blocking;

  String get url => '$server${file.path}';
}

/// Decides from the server's answer. Pure (tests).
UpdateOffer? decide(UpdateInfo? info, {required String server, required bool android, required int build, required String commit, List<String> abis = const [], String os = 'linux', bool arm = false}) {
  if (info == null) return null;
  if (android) {
    if (!isNewerBuild(info.build, build)) return null;
    final f = pickApk(info, abis);
    return f == null ? null : UpdateOffer(info: info, file: f, server: server, blocking: true);
  }
  if (commit.isEmpty || info.commit == null || info.commit == commit) return null;
  final f = pickDesktop(info, os: os, arm: arm);
  return f == null ? null : UpdateOffer(info: info, file: f, server: server, blocking: false);
}

/// Launch-time check and the pending offer the router locks onto.
class AppUpdateGate {
  AppUpdateGate._();

  /// Set when an update must be shown; the router keeps every route on /update while [locked].
  static UpdateOffer? pending;

  /// The user put off a desktop update for this session.
  static bool deferred = false;

  static bool get locked => pending != null && !deferred;

  /// Test hooks.
  @visibleForTesting
  static Future<Object?> Function(String url)? fetchJsonOverride;
  @visibleForTesting
  static ({bool android, int build, String commit})? platformOverride;

  static const timeout = Duration(seconds: 6);
  static const _ch = MethodChannel('crimson_noir/update');

  /// Asks the server (never throws; null when offline, unreachable, nothing newer, or a local build).
  static Future<UpdateOffer?> check(String? server) async {
    final p = platformOverride;
    final android = p?.android ?? (!kIsWeb && Platform.isAndroid);
    final build = p?.build ?? kAppBuild;
    final commit = p?.commit ?? kAppCommit;
    if (android ? build <= 0 : commit.isEmpty) return null; // local / branch build: never ask
    final base = (server == null || server.trim().isEmpty ? kDefaultServer : server.trim()).replaceAll(RegExp(r'/+$'), '');
    try {
      final j = await (fetchJsonOverride ?? _fetchJson)('$base/v1/app/latest').timeout(timeout);
      final info = UpdateInfo.fromJson(j);
      var abis = const <String>[];
      if (android && fetchJsonOverride == null) {
        try {
          abis = ((await _ch.invokeMethod<List<dynamic>>('abis')) ?? const []).map((e) => '$e').toList();
        } catch (_) {}
      } else if (android) {
        abis = const ['arm64-v8a'];
      }
      final o = decide(info, server: base, android: android, build: build, commit: commit, abis: abis, os: !kIsWeb && Platform.isWindows ? 'windows' : 'linux', arm: _isArm());
      pending = o;
      if (o != null) {
        // «نسخه‌ی تازه» notification, once per build (the card shows it in the app as well; the notification
        // reaches the user when the check ends after they left the app)
        final ja = AppSideController.I.value == AppSide.ja;
        final v = o.info.version ?? '';
        unawaited(SectionNotify.I.event(
          AppSideController.I.value,
          'update',
          ja ? NotifyText('新しいバージョン $v', 'Crimson Noir の新しいバージョンが使えます。タップして更新しましょう。') : NotifyText('نسخه‌ی تازه $v', 'نسخه‌ی تازه‌ی Crimson Noir آماده است. برای به‌روزرسانی بزن.'),
          once: '${o.info.build ?? o.info.commit ?? v}',
        ));
      }
      return o;
    } catch (_) {
      return null; // offline / server unreachable: open normally, ask again next launch
    }
  }

  static bool _isArm() {
    if (kIsWeb) return false;
    final v = Platform.version.toLowerCase();
    return v.contains('arm64') || v.contains('aarch64');
  }

  static Future<Object?> _fetchJson(String url) async {
    final dio = Dio(BaseOptions(connectTimeout: timeout, receiveTimeout: timeout, responseType: ResponseType.json));
    final r = await dio.get<Object?>(url);
    return r.data;
  }

  /// Hands a verified APK to Android's installer. Returns 'started', 'need_permission' (the user must allow
  /// installs from this app; Settings was opened) or an error text.
  static Future<String> install(String apkPath) async {
    try {
      return (await _ch.invokeMethod<String>('install', {'path': apkPath})) ?? 'error';
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  static Future<bool> canInstall() async {
    try {
      return (await _ch.invokeMethod<bool>('canInstall')) ?? true;
    } catch (_) {
      return true;
    }
  }
}

/// SHA-256 of a file, off the UI thread.
Future<String> sha256OfFile(String path) => Isolate.run(() async {
      final d = await sha256.bind(File(path).openRead()).first;
      return d.toString();
    });

/// True when [path] has exactly [expected] as its SHA-256 (lowercase hex).
Future<bool> fileMatchesSha(String path, String expected) async {
  if (!File(path).existsSync()) return false;
  return (await sha256OfFile(path)) == expected.toLowerCase();
}

class DownloadProgress {
  const DownloadProgress(this.received, this.total);
  final int received, total;
  double? get fraction => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
}

class ChecksumMismatch implements Exception {
  const ChecksumMismatch();
  @override
  String toString() => 'checksum mismatch';
}

/// Downloads [url] to `[dir]/<name>` with resume: bytes already in `<name>.part` are kept and only the rest is asked
/// for (HTTP Range). The finished file must match [sha256]; a mismatch deletes it (next try starts clean).
/// Returns the verified file path.
class UpdateDownloader {
  UpdateDownloader({Dio? dio}) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 60)));
  final Dio _dio;
  CancelToken? _cancel;

  /// Test hooks: where the APK goes, and the downloader the update card uses.
  @visibleForTesting
  static Directory? debugDir;
  static UpdateDownloader Function()? debugFactory; // tests only (read by the update card)

  static Future<Directory> defaultDir() async {
    if (debugDir != null) return debugDir!;
    final d = Directory('${(await getApplicationSupportDirectory()).path}/update');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  void cancel() => _cancel?.cancel();

  Future<String> download({required String url, required String name, required String sha256, required Directory dir, int size = 0, void Function(DownloadProgress p)? onProgress}) async {
    final done = File('${dir.path}/$name');
    if (await fileMatchesSha(done.path, sha256)) return done.path;
    if (done.existsSync()) done.deleteSync();
    // older downloads of other versions: free the space
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('/$name.part') && f.path != done.path && (f.path.endsWith('.apk') || f.path.endsWith('.part'))) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    final part = File('${dir.path}/$name.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (size > 0 && have > size) {
      part.deleteSync();
      have = 0;
    }
    if (size == 0 || have < size) {
      _cancel = CancelToken();
      final resp = await _dio.get<ResponseBody>(
        url,
        options: Options(responseType: ResponseType.stream, headers: have > 0 ? {'range': 'bytes=$have-'} : null, validateStatus: (s) => s == 200 || s == 206 || s == 416),
        cancelToken: _cancel,
      );
      final status = resp.statusCode ?? 0;
      if (status == 416) {
        // nothing left to send: the .part is complete (or broken; the checksum decides)
      } else {
        if (status == 200 && have > 0) have = 0; // server ignored Range: start over
        final total = size > 0 ? size : have + (int.tryParse(resp.headers.value('content-length') ?? '') ?? 0);
        final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
        var got = have;
        try {
          await for (final chunk in resp.data!.stream) {
            sink.add(chunk);
            got += chunk.length;
            onProgress?.call(DownloadProgress(got, total));
          }
        } finally {
          await sink.flush();
          await sink.close();
        }
      }
    }
    if (!await fileMatchesSha(part.path, sha256)) {
      try {
        part.deleteSync();
      } catch (_) {}
      throw const ChecksumMismatch();
    }
    part.renameSync(done.path);
    return done.path;
  }
}

/// "178.1 MB" / "۱۷۸٫۱ مگابایت" style sizes.
String sizeLabel(int bytes, {required bool ja}) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  final s = mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1);
  if (ja) return '$s MB';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final digits = s.replaceAll('.', '٫').split('').map((c) => RegExp(r'\d').hasMatch(c) ? fa[int.parse(c)] : c).join();
  return '$digits مگابایت';
}
