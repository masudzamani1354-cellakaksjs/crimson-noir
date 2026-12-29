// Encyclopedia article bodies (docs/encyclopedia-schema.md): the long `sections` of v2 articles live in
// assets/content/ency_sections.json.gz ({id: sections}), decoded off the UI thread on the first article opened and
// kept while the app runs. A server pack (learn_packs/ency_sections.json.gz, same shape) wins per id when present.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../learn/learn_pack.dart';

class EncyBodies {
  EncyBodies._();
  static Future<Map<String, List<Map<String, dynamic>>>>? _all;

  /// Tests: replace the loader.
  static Future<Map<String, List<Map<String, dynamic>>>> Function()? loaderOverride;

  static Future<Map<String, List<Map<String, dynamic>>>> _load() async {
    if (loaderOverride != null) return loaderOverride!();
    final out = <String, List<Map<String, dynamic>>>{};
    try {
      final b = await rootBundle.load('assets/content/ency_sections.json.gz');
      out.addAll(await compute(decodeEncyBodies, b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes)));
    } catch (_) {}
    try {
      final f = File(p.join((await LearnPacks.supportDir()).path, 'learn_packs', 'ency_sections.json.gz'));
      if (f.existsSync()) out.addAll(await compute(decodeEncyBodies, f.readAsBytesSync()));
    } catch (_) {}
    return out;
  }

  static int _rev = -1;

  static Future<List<Map<String, dynamic>>> of(String id) async {
    // a server update merged while the app runs (LearnPacks.revision) is read on the next article, no restart
    if (_rev != LearnPacks.revision.value) {
      _rev = LearnPacks.revision.value;
      _all = null;
    }
    final all = await (_all ??= _load());
    return all[id] ?? const [];
  }

  /// A downloaded body pack was saved: read it again on the next article.
  static void invalidate() => _all = null;

  @visibleForTesting
  static void reset() {
    _all = null;
    _rev = -1;
    loaderOverride = null;
  }
}

/// gzip JSON {id: [section…]} → map (runs in a background isolate).
Map<String, List<Map<String, dynamic>>> decodeEncyBodies(Uint8List gz) {
  final j = jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;
  return {
    for (final e in j.entries)
      if (e.value is List) e.key: [for (final s in e.value as List) if (s is Map) s.cast<String, dynamic>()],
  };
}

/// The sections a side reads: Persian side the `fa` sections, Japanese side the `ja` ones (each written in that
/// language from its own source; no translation).
List<Map<String, dynamic>> sectionsFor(List<Map<String, dynamic>> all, {required bool ja}) => [
      for (final s in all)
        if (((ja ? s['ja'] : s['fa']) as String? ?? '').trim().isNotEmpty) s,
    ];
