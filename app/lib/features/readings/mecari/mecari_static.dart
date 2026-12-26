// Mecari readings and pitch accent precomputed for the bundled content (grammar examples, register lines,
// exercise answers, dialogue lines, phrasebook items) by tools/mecari/precompute.py →
// assets/db/mecari_content.json.gz. Looked up by the exact Japanese text.
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
          final raw = gzip.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
          return _instance = parse(utf8.decode(raw));
        } catch (e) {
          debugPrint('mecari: bundled readings unavailable: $e');
          return null;
        }
      }();

  @visibleForTesting
  static MecariStatic parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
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

  MecariAnalysis? lookup(String text) {
    final hit = _parsed[text];
    if (hit != null) return hit;
    final v = _items[text];
    if (v is! List) return null;
    return _parsed[text] = MecariAnalysis.fromCompact(text, v);
  }
}
