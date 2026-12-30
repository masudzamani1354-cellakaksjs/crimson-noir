// Persian-headword dictionary for the Japanese-speaker side: look a Persian word up → its Japanese meanings
// (twin of the Persian side's JMdict dictionary). Data: assets/content/fa_dict.json.gz, built by
// tools/dict_fa/build_fa_headwords.py from licence-safe sources, every meaning labelled:
//   wt — English Wiktionary translation tables (the Persian and the Japanese word sit in the same English sense box)
//   jm — a JMdict word whose Persian gloss in this app (a machine translation, 「機械翻訳」) is this Persian word
// Readings: Wiktionary's Iranian pronunciation (IPA) written in Latin; a word without one shows no reading.
//
// Lag-free search: the 2 MB file is unzipped, decoded and indexed on a long-lived background isolate
// ([FaDictWorker]); each keystroke sends one small message there and only the top results come back; an answer
// for an old keystroke is dropped. [FaDictIndex] is the pure index (tested directly).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../dictionary/user_store.dart' show normalizePersian;

/// One Japanese meaning of a Persian headword.
class FaDictMeaning {
  const FaDictMeaning(this.ja, this.kana, this.src, this.ref);
  final String ja, kana;

  /// 'wt' (Wiktionary translation table) or 'jm' (JMdict + the app's machine-translated Persian gloss).
  final String src;

  /// wt: the English entry and sense ("cat — domestic species"); jm: the JMdict entry id.
  final Object ref;
}

class FaDictEntry {
  const FaDictEntry({required this.fa, required this.vowelled, required this.reading, required this.pos, required this.en, required this.ja});
  final String fa, vowelled, reading, pos;
  final List<String> en;
  final List<FaDictMeaning> ja;

  static FaDictEntry fromRow(List<dynamic> r) => FaDictEntry(
        fa: r[0] as String,
        vowelled: r[1] as String,
        reading: r[2] as String,
        pos: r[3] as String,
        en: (r[4] as List).cast<String>(),
        ja: [for (final m in (r[5] as List).cast<List<Object?>>()) FaDictMeaning(m[0] as String, m[1] as String, m[2] as String, m[3] as Object)],
      );

  List<dynamic> toRow() => [fa, vowelled, reading, pos, en, [for (final m in ja) [m.ja, m.kana, m.src, m.ref]]];
}

String _faKey(String s) => normalizePersian(s).replaceAll(' ', '').replaceAll('\u200c', '');
String _latKey(String s) => s.toLowerCase().replaceAll('ā', 'a').replaceAll(RegExp(r"[' \-]"), '');
final _persianRe = RegExp(r'[\u0600-\u06ff]');
final _japaneseRe = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff]');

/// The index: Persian keys (harakat/ZWNJ/Arabic letter forms folded), Latin reading keys (ā = a, ' ignored) and
/// Japanese words (search the other way: 猫 → گربه).
class FaDictIndex {
  FaDictIndex(this.rows) {
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      _fa.add((_faKey(r[0] as String), i));
      final lat = r[2] as String;
      if (lat.isNotEmpty) _lat.add((_latKey(lat), i));
      for (final m in (r[5] as List).cast<List<Object?>>()) {
        _ja.putIfAbsent(m[0] as String, () => []).add(i);
        final k = m[1] as String;
        if (k.isNotEmpty) _ja.putIfAbsent(k, () => []).add(i);
      }
    }
    int cmp((String, int) a, (String, int) b) => a.$1.compareTo(b.$1);
    _fa.sort(cmp);
    _lat.sort(cmp);
  }

  final List<List<dynamic>> rows;
  final _fa = <(String, int)>[];
  final _lat = <(String, int)>[];
  final _ja = <String, List<int>>{};

  int get length => rows.length;

  static int _lower(List<(String, int)> l, String k) {
    var lo = 0, hi = l.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (l[mid].$1.compareTo(k) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Rows for [q]: exact match first, then words starting with it (shortest first), then words containing it.
  List<int> search(String q, {int limit = 40}) {
    q = q.trim();
    if (q.isEmpty) return const [];
    final out = <int>[];
    final seen = <int>{};
    void add(int i) {
      if (out.length < limit && seen.add(i)) out.add(i);
    }

    if (_persianRe.hasMatch(q)) {
      final k = _faKey(q);
      final pre = <(String, int)>[];
      for (var i = _lower(_fa, k); i < _fa.length && _fa[i].$1.startsWith(k); i++) {
        pre.add(_fa[i]);
      }
      pre.sort((a, b) => a.$1.length != b.$1.length ? a.$1.length.compareTo(b.$1.length) : _rank(a.$2).compareTo(_rank(b.$2)));
      for (final p in pre) {
        add(p.$2);
      }
      if (out.length < limit && k.length >= 2) {
        for (final p in _fa) {
          if (out.length >= limit) break;
          if (p.$1.contains(k)) add(p.$2);
        }
      }
    } else if (_japaneseRe.hasMatch(q)) {
      for (final i in _ja[q] ?? const <int>[]) {
        add(i);
      }
    } else {
      final k = _latKey(q);
      if (k.isEmpty) return const [];
      final pre = <(String, int)>[];
      for (var i = _lower(_lat, k); i < _lat.length && _lat[i].$1.startsWith(k); i++) {
        pre.add(_lat[i]);
      }
      pre.sort((a, b) => a.$1.length.compareTo(b.$1.length));
      for (final p in pre) {
        add(p.$2);
      }
    }
    return out;
  }

  /// Entries with a Japanese meaning from Wiktionary come before machine-translated-only ones.
  int _rank(int i) => (rows[i][5] as List).cast<List<Object?>>().any((m) => m[2] == 'wt') ? 0 : 1;
}

/// Decodes the asset bytes (gzip JSON) to the meta map + rows.
Map<String, dynamic> decodeFaDict(Uint8List gz) => jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>;

/// The long-lived search isolate (inline under `flutter test`, where isolates do not run in the fake clock).
class FaDictWorker {
  FaDictWorker._();
  static final FaDictWorker instance = FaDictWorker._();

  /// Test seam: where the asset comes from.
  static Future<Uint8List> Function() loadAsset = () async => (await rootBundle.load('assets/content/fa_dict.json.gz')).buffer.asUint8List();

  static bool useIsolate = !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  Future<void>? _ready;
  SendPort? _send;
  FaDictIndex? _inline;
  Map<String, dynamic> meta = const {};
  int _seq = 0;
  final _pending = <int, Completer<List<FaDictEntry>>>{};

  Future<void> start() => _ready ??= _start().catchError((Object e) {
        _ready = null;
        throw e;
      });

  Future<void> _start() async {
    final bytes = await loadAsset();
    if (!useIsolate) {
      final m = decodeFaDict(bytes);
      _inline = FaDictIndex((m['e'] as List).cast<List<dynamic>>());
      meta = {...m}..remove('e');
      return;
    }
    final rx = ReceivePort();
    final first = Completer<SendPort>();
    final metaC = Completer<Map<String, dynamic>>();
    rx.listen((msg) {
      if (msg is SendPort) {
        first.complete(msg);
      } else if (msg is Map && msg['meta'] != null) {
        metaC.complete((msg['meta'] as Map).cast<String, dynamic>());
      } else if (msg is List && msg.length == 2) {
        final c = _pending.remove(msg[0] as int);
        c?.complete([for (final r in (msg[1] as List)) FaDictEntry.fromRow((r as List).cast<dynamic>())]);
      }
    });
    await Isolate.spawn(_main, [rx.sendPort, TransferableTypedData.fromList([bytes])], debugName: 'cn-fa-dict');
    _send = await first.future;
    meta = await metaC.future;
  }

  static void _main(List<dynamic> args) {
    final out = args[0] as SendPort;
    final bytes = (args[1] as TransferableTypedData).materialize().asUint8List();
    final m = decodeFaDict(bytes);
    final idx = FaDictIndex((m['e'] as List).cast<List<dynamic>>());
    final rx = ReceivePort();
    out.send(rx.sendPort);
    out.send({'meta': {...m}..remove('e')});
    rx.listen((msg) {
      final l = msg as List;
      final ids = idx.search(l[1] as String, limit: l[2] as int);
      out.send([l[0], [for (final i in ids) idx.rows[i]]]);
    });
  }

  /// Top entries for [q] (Persian, a Latin reading, or a Japanese word).
  Future<List<FaDictEntry>> search(String q, {int limit = 40}) async {
    await start();
    final inline = _inline;
    if (inline != null) return [for (final i in inline.search(q, limit: limit)) FaDictEntry.fromRow(inline.rows[i])];
    final id = ++_seq;
    final c = _pending[id] = Completer<List<FaDictEntry>>();
    _send!.send([id, q, limit]);
    return c.future;
  }

  @visibleForTesting
  void resetForTests() {
    _ready = null;
    _send = null;
    _inline = null;
    meta = const {};
  }
}
