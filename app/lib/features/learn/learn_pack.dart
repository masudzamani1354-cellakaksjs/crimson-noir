// Academy content packs (particles, verbs, keigo, culture, ency, fa_course — KV keys academy-<name with - for _>):
// bundled JSON (assets/content/<name>.json) + an update from the server (GET /v1/packs/academy-<name>, a KV entry
// uploaded with wrangler; public and read-only, like the Irodori pack). The update is merged into the bundled pack
// entry by entry (same id → replaced, new id → added), so old entries stay and new or changed ones are shown with a
// «جدید / 新» badge and their date. Works the same on Android, Windows and Linux (dart:io only).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/off_main.dart';
import '../../core/notify/section_notify.dart';
import '../voice/content.dart';

class LearnPacks {
  LearnPacks._();

  /// Server address (set at start by AppServices); null/empty → bundled content only.
  static String Function()? serverUrl;

  /// Test seam / desktop: where downloaded updates are kept.
  static Future<Directory> Function() supportDir = getApplicationSupportDirectory;

  /// Bumped whenever an update was merged; screens listen and reload.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static final Map<String, Future<Map<String, dynamic>>> _cache = {};
  static final Map<String, DateTime> _lastCheck = {};

  /// The pack as the app shows it: bundled + the last downloaded update, merged. Decoded off the UI thread.
  static Future<Map<String, dynamic>> load(String name) => _cache.putIfAbsent(name, () async {
        final bundled = await ContentStore.load(name);
        Map<String, dynamic>? update;
        try {
          final f = await _file(name);
          if (f.existsSync()) update = (await OffMain.readJsonFile(f.path)) as Map<String, dynamic>?;
        } catch (_) {
          update = null; // a broken download never hides the bundled content
        }
        final merged = mergePack(bundled, update);
        unawaited(refresh(name));
        return merged;
      }).then((v) => v, onError: (Object e) {
        _cache.remove(name);
        throw e;
      });

  static Future<File> _file(String name) async => File(p.join((await supportDir()).path, 'learn_packs', '$name.json'));

  /// Asks the server for a newer version (at most every 6 hours per pack). Quiet on any failure (offline, 404).
  static Future<bool> refresh(String name, {bool force = false, HttpClient Function()? client}) async {
    final base = serverUrl?.call() ?? '';
    if (base.isEmpty) return false;
    final last = _lastCheck[name];
    if (!force && last != null && DateTime.now().difference(last) < const Duration(hours: 6)) return false;
    _lastCheck[name] = DateTime.now();
    try {
      final c = (client ?? HttpClient.new)()..connectionTimeout = const Duration(seconds: 8);
      final req = await c.getUrl(Uri.parse('${base.replaceAll(RegExp(r'/+$'), '')}/v1/packs/academy-${name.replaceAll('_', '-')}'));
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return false;
      }
      final body = await res.transform(utf8.decoder).join();
      final j = await OffMain.decodeJson(body);
      if (j is! Map || j['version'] is! int) return false;
      final f = await _file(name);
      // the previous update can be MBs: read it off the UI thread, write the new one asynchronously
      final old = f.existsSync() ? ((await OffMain.readJsonFile(f.path)) as Map)['version'] : null;
      if (old is int && old >= (j['version'] as int)) return false;
      final bundled = await ContentStore.load(name);
      if ((bundled['version'] as int? ?? 0) >= (j['version'] as int)) return false;
      await f.parent.create(recursive: true);
      await f.writeAsString(body, flush: true);
      unawaited(_cache.remove(name)?.catchError((Object _) => <String, dynamic>{})); // the old load is dropped, not awaited
      revision.value++;
      final (fa, ja) = notifyPackLabel(name);
      SectionNotify.I.packsArrived(fa, ja, once: '$name.v${j['version']}');
      return true;
    } catch (_) {
      return false;
    }
  }

  static void clearForTests() {
    _cache.clear();
    _lastCheck.clear();
  }
}

/// Merges a server update into the bundled pack. Every list of maps with an `id` is merged by id: an entry with the
/// same id is replaced, a new id is appended. An entry whose `updated` date is later than the bundled pack's
/// `updated` (or that is not in the bundled pack at all) gets `_new: true`. Other keys: the update wins.
@visibleForTesting
Map<String, dynamic> mergePack(Map<String, dynamic> bundled, Map<String, dynamic>? update) {
  if (update == null || (update['version'] as int? ?? 0) <= (bundled['version'] as int? ?? 0)) return bundled;
  final since = bundled['updated'] as String? ?? '';
  final out = Map<String, dynamic>.of(bundled);
  update.forEach((k, v) {
    final b = bundled[k];
    if (v is List && b is List && v.every((e) => e is Map && e['id'] != null)) {
      final byId = <Object?, int>{};
      final list = <dynamic>[for (final e in b) e];
      for (var i = 0; i < list.length; i++) {
        if (list[i] is Map) byId[(list[i] as Map)['id']] = i;
      }
      for (final e in v.cast<Map>()) {
        final m = Map<String, dynamic>.of(e.cast<String, dynamic>());
        final isNew = !byId.containsKey(m['id']) || (m['updated'] as String? ?? '').compareTo(since) > 0;
        if (isNew) m['_new'] = true;
        final at = byId[m['id']];
        if (at != null) {
          list[at] = m;
        } else {
          list.add(m);
        }
      }
      out[k] = list;
    } else {
      out[k] = v;
    }
  });
  return out;
}

