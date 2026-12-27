// Mecari readings and pitch accent precomputed for the bundled content (grammar examples, register lines,
// exercise answers, dialogue lines, phrasebook items) by tools/mecari/precompute.py →
// assets/db/mecari_content.json.gz. Looked up by the exact Japanese text.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/off_main.dart';
import 'mecari_models.dart';

class MecariStatic {
  MecariStatic._(this.engine, this._items);

  static const asset = 'assets/db/mecari_content.json.gz';

  /// engine info from the file (binding, model release + SHA-256).
  final Map<String, dynamic> engine;
  final Map<String, dynamic> _items;
  final Map<String, MecariAnalysis> _parsed = {};

  static MecariStatic? _instance;
  static Future<MecariStatic?>? _loading;
  static AssetBundle bundle = rootBundle;

  /// The loaded store, or null before [load] finished (or when the asset is missing).
  static MecariStatic? get instanceOrNull => _instance;

  static Future<MecariStatic?> load() => _loading ??= () async {
        try {
          final data = await bundle.load(asset);
          final gz = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
          // gunzip + decode (a few MB of JSON) on a background isolate: on a slow phone this froze the first
          // screen for hundreds of ms (audit 2026-12-27)
          final j = await OffMain.decodeGzJson(gz);
          return _instance = fromJson(j as Map<String, dynamic>);
        } catch (e) {
          debugPrint('mecari: bundled readings unavailable: $e');
          return null;
        }
      }();

  @visibleForTesting
  static MecariStatic parse(String json) => fromJson(jsonDecode(json) as Map<String, dynamic>);

  static MecariStatic fromJson(Map<String, dynamic> j) {
    if (j['v'] != 1) throw FormatException('mecari_content: unknown version ${j['v']}');
    return MecariStatic._((j['engine'] as Map).cast<String, dynamic>(), (j['items'] as Map).cast<String, dynamic>());
  }

  @visibleForTesting
  static void debugUse(MecariStatic? s) {
    _instance = s;
    _loading = s == null ? null : Future.value(s);
  }

  int get length => _items.length;
  Iterable<String> get texts => _items.keys;

  /// Parsed analyses kept for reuse; the raw compact form stays in [_items], so this only bounds re-parsing.
  static const maxParsed = 600;

  MecariAnalysis? lookup(String text) {
    final hit = _parsed.remove(text);
    if (hit != null) return _parsed[text] = hit; // most recently used last
    final v = _items[text];
    if (v is! List) return null;
    if (_parsed.length >= maxParsed) _parsed.remove(_parsed.keys.first);
    return _parsed[text] = MecariAnalysis.fromCompact(text, v);
  }

  /// Memory pressure: drop the parsed copies (they are rebuilt from the compact data on demand).
  void trim() => _parsed.clear();
}
