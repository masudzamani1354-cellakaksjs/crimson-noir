// Bundled voice content: phrasebook, dialogues and the JLPT grammar course (assets/content/*.json, built by
// data/voice/build_content.py; romaji in them comes from the app's own engine at build time).
import 'package:flutter/services.dart';

import '../../audio/karaoke.dart';
import '../../core/off_main.dart';
import '../../audio/widgets/speak.dart';

class ContentStore {
  static final Map<String, Future<Map<String, dynamic>>> _cache = {};
  static AssetBundle bundle = rootBundle;

  /// One load per file however many screens ask at once; the (up to MB-sized) JSON is decoded off the UI thread,
  /// and a failed load is not cached, so the next open tries again (audit 2026-12-27).
  static Future<Map<String, dynamic>> load(String name) => _cache.putIfAbsent(name, () {
        final f = () async {
          final raw = await bundle.loadString('assets/content/$name.json', cache: false);
          return (await OffMain.decodeJson(raw)) as Map<String, dynamic>;
        }();
        f.then((_) {}, onError: (Object _) {
          _cache.remove(name);
        });
        return f;
      });

  static void clear() => _cache.clear();
}

/// A Japanese line with everything the karaoke view needs.
class JaLine {
  JaLine(this.id, this.ja, this.fa, this.tokens, {this.reviewed = true, this.en});
  final String id;
  final String ja;
  final String fa;
  final String? en;
  final List<KToken> tokens;

  /// false when the engine's reading could not be confirmed against the intended kana (shown as a note).
  final bool reviewed;

  factory JaLine.fromJson(Map<String, dynamic> j) =>
      JaLine(j['id'] as String? ?? '', j['ja'] as String, j['fa'] as String? ?? '', tokensFromJson(j['tok'] as List?), reviewed: (j['rv'] ?? 'ok') == 'ok', en: j['en'] as String?);
}
