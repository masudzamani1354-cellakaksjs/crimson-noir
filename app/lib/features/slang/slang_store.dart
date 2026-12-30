// Loads the slang packs (bundled copy, or a newer verified copy downloaded from the server), keeps favourites and
// checks the server for updates.
//
// Update protocol (backend GET /v1/packs/<name>/meta → {name, version, sha256, bytes}; GET /v1/packs/<name> → the
// JSON): a server pack is installed only when its version is higher than the one in use, its SHA-256 equals the
// meta's, and it parses and passes [validatePack]. It is saved under <app support>/slang/<name>.json with a
// <name>.meta.json beside it; a broken or older file is ignored and the bundled pack is used.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/off_main.dart';
import '../../core/notify/section_notify.dart';
import 'slang_model.dart';
import '../../core/mode/app_side.dart';

typedef SlangFetch = Future<(int status, Uint8List body)> Function(Uri url);

class SlangUpdateResult {
  const SlangUpdateResult(this.updated, this.version, {this.message});
  final bool updated;
  final int version;
  final String? message;
}

class SlangStore extends ChangeNotifier {
  SlangStore({AssetBundle? bundle, Future<Directory> Function()? supportDir, this.fetch, String Function()? baseUrl})
      : _bundle = bundle ?? rootBundle,
        _supportDir = supportDir ?? getApplicationSupportDirectory,
        _baseUrl = baseUrl;

  /// Every pack: three sections («اصطلاحات» slang, «کنایه» idioms, «ضرب‌المثل» proverbs) × two sides (-ja = Japanese
  /// to learn, explained in Persian; -fa = Persian to learn, explained in Japanese). One file per section and side,
  /// so a screen parses only the pack it shows.
  static const sections = ['slang', 'kinaye', 'proverb'];
  static const packs = ['slang-ja', 'slang-fa', 'kinaye-ja', 'kinaye-fa', 'proverb-ja', 'proverb-fa'];
  static String assetOf(String name) => 'assets/content/${name.replaceAll('-', '_')}.json';
  static final _assets = {for (final n in packs) n: assetOf(n)};
  static const favKey = 'slang.favorites';
  static const lastCheckKey = 'slang.lastCheck';

  static SlangStore? _instance;
  static SlangStore get instance => _instance ??= SlangStore();
  static set instance(SlangStore? s) => _instance = s;

  /// Supplies the server address (set by the app at start, like IrodoriStore.serverUrl).
  static String Function()? serverUrl;

  final AssetBundle _bundle;
  final Future<Directory> Function() _supportDir;
  final String Function()? _baseUrl;

  /// Test seam for HTTP.
  final SlangFetch? fetch;

  final Map<String, SlangPack> _packs = {};
  final Map<String, Future<SlangPack>> _loading = {};
  Set<String>? _fav;

  SlangPack? pack(String name) => _packs[name];

  Future<Directory> _dir() async => Directory(p.join((await _supportDir()).path, 'slang'));

  /// The pack in use: the downloaded copy when it is valid and newer than the bundled one, else the bundled copy.
  /// Parsing (and search-key building) runs off the UI thread.
  Future<SlangPack> load(String name) {
    final have = _packs[name];
    if (have != null) return Future.value(have);
    return _loading.putIfAbsent(name, () async {
      try {
        final bundledRaw = await _bundle.loadString(_assets[name]!, cache: false);
        var best = await parseSlangPackInBackground(bundledRaw);
        try {
          final f = File(p.join((await _dir()).path, '$name.json'));
          if (f.existsSync()) {
            final raw = await f.readAsString();
            final dl = await parseSlangPackInBackground(raw);
            if (dl.version > best.version) best = dl;
          }
        } catch (_) {
          // a damaged download is ignored (the bundled pack is always valid: test/slang_pack_test.dart)
        }
        _packs[name] = best;
        return best;
      } finally {
        unawaited(Future(() => _loading.remove(name)));
      }
    });
  }

  // ---- favourites ----
  Future<Set<String>> favorites() async {
    final f = _fav;
    if (f != null) return f;
    final sp = await SharedPreferences.getInstance();
    return _fav = (sp.getStringList(favKey) ?? const []).toSet();
  }

  bool isFavorite(String id) => _fav?.contains(id) ?? false;

  Future<void> toggleFavorite(String id) async {
    final f = await favorites();
    if (!f.remove(id)) f.add(id);
    notifyListeners();
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(favKey, f.toList()..sort());
  }

  // ---- server updates ----
  String? _server() {
    final b = (_baseUrl ?? serverUrl)?.call().trim() ?? '';
    return b.isEmpty ? null : b.replaceAll(RegExp(r'/+$'), '');
  }

  Future<(int, Uint8List)> _get(Uri u) async {
    final f = fetch;
    if (f != null) return f(u);
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await c.getUrl(u).timeout(const Duration(seconds: 15));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final b = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(const Duration(seconds: 30))) {
        b.add(chunk);
        if (b.length > 8 * 1024 * 1024) throw const HttpException('pack too large');
      }
      return (res.statusCode, b.takeBytes());
    } finally {
      c.close(force: true);
    }
  }

  /// Checks every pack once; with [force] false at most every 12 hours. Never throws: the result says what
  /// happened (offline, no server set, up to date, updated to version N).
  Future<List<SlangUpdateResult>> checkForUpdates({bool force = false}) async {
    final base = _server();
    if (base == null) return [SlangUpdateResult(false, 0, message: tr('نشانی سرور در تنظیمات نیست.', '設定にサーバーのアドレスがありません。'))];
    final sp = await SharedPreferences.getInstance();
    final last = sp.getInt(lastCheckKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - last < const Duration(hours: 12).inMilliseconds) return const [];
    final out = <SlangUpdateResult>[];
    for (final name in packs) {
      out.add(await _checkOne(base, name));
    }
    if (out.every((r) => r.message == null || r.updated)) await sp.setInt(lastCheckKey, now);
    return out;
  }

  Future<SlangUpdateResult> _checkOne(String base, String name) async {
    try {
      final current = await load(name);
      final (ms, mb) = await _get(Uri.parse('$base/v1/packs/$name/meta'));
      if (ms == 404) return SlangUpdateResult(false, current.version, message: tr('بسته روی سرور نیست.', 'パックがサーバーにありません。'));
      if (ms != 200) return SlangUpdateResult(false, current.version, message: tr('خطای سرور ($ms)', 'サーバーのエラー（$ms）'));
      final meta = jsonDecode(utf8.decode(mb)) as Map<String, dynamic>;
      final v = (meta['version'] as num?)?.toInt() ?? 0;
      final sha = (meta['sha256'] as String? ?? '').toLowerCase();
      if (v <= current.version) return SlangUpdateResult(false, current.version);
      final (bs, body) = await _get(Uri.parse('$base/v1/packs/$name'));
      if (bs != 200) return SlangUpdateResult(false, current.version, message: tr('دانلود نشد ($bs)', 'ダウンロードできませんでした（$bs）'));
      if (sha.isEmpty || sha256.convert(body).toString() != sha) {
        return SlangUpdateResult(false, current.version, message: tr('SHA-256 بسته‌ی دانلودی درست نیست؛ نصب نشد.', 'ダウンロードしたパックの SHA-256 が合いません。入れていません。'));
      }
      final raw = utf8.decode(body);
      final next = await parseSlangPackInBackground(raw);
      if (next.name != name || next.version != v) {
        return SlangUpdateResult(false, current.version, message: tr('بسته‌ی دانلودی با اطلاعات سرور جور نیست.', 'ダウンロードしたパックがサーバーの情報と合いません。'));
      }
      final dir = await _dir();
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final tmp = File(p.join(dir.path, '$name.json.part'));
      await tmp.writeAsBytes(body, flush: true);
      await tmp.rename(p.join(dir.path, '$name.json'));
      await File(p.join(dir.path, '$name.meta.json')).writeAsString(jsonEncode({'version': v, 'sha256': sha, 'bytes': body.length}));
      _packs[name] = next;
      notifyListeners();
      final (fa, ja) = notifyPackLabel(name);
      SectionNotify.I.packsArrived(fa, ja, once: '$name.v$v');
      return SlangUpdateResult(true, v);
    } on FormatException catch (e) {
      return SlangUpdateResult(false, _packs[name]?.version ?? 0, message: tr('بسته‌ی سرور معتبر نیست: ${e.message}', 'サーバーのパックが正しくありません：${e.message}'));
    } catch (e) {
      return SlangUpdateResult(false, _packs[name]?.version ?? 0, message: tr('اتصال به سرور برقرار نشد.', 'サーバーにつながりませんでした。'));
    }
  }

  @visibleForTesting
  void debugClear() {
    _packs.clear();
    _loading.clear();
    _fav = null;
  }
}

/// [SlangPack.parse] on a background isolate. Top-level on purpose: a closure made inside a [SlangStore] method
/// carries the store (its map of in-flight Futures) into the isolate message, which Dart refuses
/// ("object is unsendable … _loading in Instance of 'SlangStore'", perf tour 2026-12-28).
Future<SlangPack> parseSlangPackInBackground(String raw) =>
    OffMain.run(() => SlangPack.parse(raw), debugName: 'cn-slang-parse');
