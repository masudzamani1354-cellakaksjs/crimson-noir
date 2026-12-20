// Authoritative on-device romaji for Crimson Noir.
//
// Pipeline: text -> kuromoji (pure-Dart port of kuromoji.js; Viterbi lattice over the IPADIC
// dictionary, MeCab-compatible features) -> word grouping by part of speech -> dictionary
// readings -> Modified Hepburn (kana_hepburn.dart). Numeral + counter compounds that IPADIC splits
// take their reading from JMdict (counter_readings.g.dart). Morpheme boundaries inside words come
// from JmdictFurigana (小売 = kouri; reading_tables.g.dart). A morpheme without a dictionary reading
// is never guessed: it is returned flagged `uncertain` with its original text. A word with two or
// more frequency-marked JMdict readings that fit (生物 seibutsu / namamono) keeps ALL of them as
// `candidates` unless a certain context rule decides; the app then asks the AI for the reading
// that fits the sentence (ReadingResolver) and shows every candidate either way.
//
// Why kuromoji and not a native MeCab binding: it is pure Dart, so it runs identically on every
// Android ABI (arm64-v8a, armeabi-v7a, x86_64) with no NDK build, and it is testable on the CI host.
// The analyzer runs in a long-lived background isolate so the UI never stalls.
import 'dart:async';
import 'dart:isolate';

import 'package:kuromoji/kuromoji.dart';
// ignore: implementation_imports
import 'package:kuromoji/src/tokenizer.dart' show Tokenizer;

import 'kana_hepburn.dart';
import 'romaji_core.dart';

export 'romaji_core.dart' show ReadingCand;
export 'kana_hepburn.dart' show kanaToHepburn, readingToHepburn, toHiragana, toKatakana, isKana, foldRomaji, romajiToHiragana;

class RomajiToken {
  RomajiToken({
    required this.surface,
    this.reading,
    required this.romaji,
    this.uncertain = false,
    this.lemma,
    this.pos,
    this.candidates = const [],
    this.rule,
  });

  /// Original text of the word (or punctuation / whitespace).
  final String surface;

  /// Dictionary reading in katakana, null when the dictionary has none (or for punctuation).
  final String? reading;

  /// Modified Hepburn. For an uncertain token this is the original text, never a guess.
  final String romaji;
  final bool uncertain;

  /// Dictionary form of the word (食べました -> 食べる), from the analyzer; null for punctuation.
  final String? lemma;

  /// Part of speech of the word's head (IPADIC: 名詞, 動詞, 助詞 …); null for punctuation.
  final String? pos;

  /// Two or more JMdict readings that fit this word, most frequent first (empty when certain).
  /// While ambiguous, [romaji] lists them all separated by '/'.
  final List<ReadingCand> candidates;

  /// The certain context rule that fixed the reading, if any ('tsuitachi', 'nan-before-の', ...).
  final String? rule;

  bool get ambiguous => candidates.length > 1;

  @override
  String toString() => '$surface[$reading]→$romaji${uncertain ? '?' : ''}${ambiguous ? '{${candidates.map((c) => c.romaji).join('|')}}' : ''}';
}

class RomajiResult {
  RomajiResult({required this.romaji, required this.tokens, required this.hasUncertain});

  /// Whole romaji line. Uncertain words appear as `[原文?]`.
  final String romaji;
  final List<RomajiToken> tokens;
  final bool hasUncertain;

  /// Indexes (into [tokens]) of words with several possible readings.
  List<int> get ambiguousIndexes => [for (var i = 0; i < tokens.length; i++) if (tokens[i].ambiguous) i];

  /// The romaji line with [choices] (token index -> chosen katakana reading) applied; ambiguous
  /// words without a choice keep all their readings ('ashita/asu').
  String romajiWith(Map<int, String> choices) {
    final core = <CoreToken>[];
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      var rom = t.romaji;
      final pick = choices[i];
      if (pick != null) {
        for (final c in t.candidates) {
          if (c.reading == pick) rom = c.romaji;
        }
      }
      final kind = t.reading == null && !t.uncertain && t.lemma == null
          ? (t.surface.trim().isEmpty ? TokenKind.space : TokenKind.punct)
          : TokenKind.word;
      core.add(CoreToken(t.surface, t.reading, rom, t.uncertain, kind: kind));
    }
    return joinRomaji(core);
  }
}

/// Looks a word up in an external dictionary (JMdict) and returns its readings (kana).
typedef ReadingLookup = Future<List<String>> Function(String surface);

class RomajiEngine {
  RomajiEngine._();
  static final RomajiEngine instance = RomajiEngine._();

  /// Optional second dictionary for words the analyzer does not know (set by the dictionary
  /// feature once dict.sqlite is open). Used only when it returns exactly one reading.
  ReadingLookup? fallbackLookup;

  /// Run the analyzer in the calling isolate instead of a worker (tests, or when isolates fail).
  bool useWorker = true;

  Tokenizer? _local;
  Future<Tokenizer>? _localLoading;
  SendPort? _workerPort;
  Future<SendPort>? _workerStarting;
  final Map<int, Completer<List<Object?>>> _pending = {};
  int _nextId = 0;
  ReceivePort? _replies;

  /// Starts the analyzer ahead of time (optional; the first convert() does it otherwise).
  Future<void> warmUp() async {
    if (useWorker) {
      await _ensureWorker();
    } else {
      await _ensureLocal();
    }
  }

  Future<RomajiResult> convert(String japanese) async {
    if (japanese.trim().isEmpty) {
      return RomajiResult(romaji: '', tokens: const [], hasUncertain: false);
    }
    List<CoreToken> core;
    if (useWorker) {
      try {
        final port = await _ensureWorker();
        final id = _nextId++;
        final c = Completer<List<Object?>>();
        _pending[id] = c;
        port.send([id, japanese]);
        final wire = await c.future;
        core = [for (final w in wire) CoreToken.fromWire((w as List).cast<Object?>())];
      } catch (_) {
        useWorker = false; // fall back to the local analyzer
        core = analyzeText(await _ensureLocal(), japanese);
      }
    } else {
      core = analyzeText(await _ensureLocal(), japanese);
    }
    await _applyFallback(core);
    final tokens = [
      for (final t in core)
        RomajiToken(
          surface: t.surface,
          reading: t.reading,
          romaji: t.romaji,
          uncertain: t.uncertain,
          lemma: t.lemma,
          pos: t.pos,
          candidates: t.cands ?? const [],
          rule: t.rule,
        ),
    ];
    return RomajiResult(romaji: joinRomaji(core), tokens: tokens, hasUncertain: core.any((t) => t.uncertain));
  }

  Future<void> _applyFallback(List<CoreToken> core) async {
    final look = fallbackLookup;
    if (look == null) return;
    for (final t in core) {
      if (!t.uncertain || t.kind != TokenKind.word || t.reading != null) continue;
      try {
        final readings = (await look(t.surface)).toSet().toList();
        if (readings.length == 1) {
          final r = readingToHepburn(readings.single);
          if (r != null) {
            t.romaji = r;
            t.uncertain = false;
          }
        }
      } catch (_) {
        /* keep uncertain */
      }
    }
  }

  Future<Tokenizer> _ensureLocal() {
    final t = _local;
    if (t != null) return Future.value(t);
    return _localLoading ??= TokenizerBuilder().build().then((t) => _local = t);
  }

  Future<SendPort> _ensureWorker() {
    final p = _workerPort;
    if (p != null) return Future.value(p);
    return _workerStarting ??= () async {
      final replies = ReceivePort();
      _replies = replies;
      final ready = Completer<SendPort>();
      replies.listen((msg) {
        if (msg is SendPort) {
          ready.complete(msg);
        } else if (msg is List && msg.length == 2) {
          final c = _pending.remove(msg[0] as int);
          final body = msg[1];
          if (c == null) return;
          if (body is String) {
            c.completeError(StateError(body));
          } else {
            c.complete((body as List).cast<Object?>());
          }
        }
      });
      await Isolate.spawn(_workerMain, replies.sendPort, debugName: 'romaji-engine');
      final port = await ready.future.timeout(const Duration(seconds: 60));
      _workerPort = port;
      return port;
    }();
  }

  /// Stops the worker isolate (tests).
  void dispose() {
    _workerPort?.send(null);
    _workerPort = null;
    _workerStarting = null;
    _replies?.close();
    _replies = null;
  }
}

Future<void> _workerMain(SendPort out) async {
  final inbox = ReceivePort();
  final tokenizer = await TokenizerBuilder().build();
  out.send(inbox.sendPort);
  await for (final msg in inbox) {
    if (msg == null) {
      inbox.close();
      break;
    }
    final list = msg as List;
    final id = list[0] as int;
    try {
      final tokens = analyzeText(tokenizer, list[1] as String);
      out.send([
        id,
        [for (final t in tokens) t.toWire()],
      ]);
    } catch (e) {
      out.send([id, 'romaji analysis failed: $e']);
    }
  }
}

/// Splits text into runs the analyzer can take (it must never see 、。 or an empty string),
/// analyzes each run and returns word tokens in order, punctuation and line breaks included.
List<CoreToken> analyzeText(Tokenizer tokenizer, String text) {
  final out = <CoreToken>[];
  final run = StringBuffer();
  void flush() {
    if (run.isEmpty) return;
    final s = run.toString();
    run.clear();
    final morphs = [for (final m in tokenizer.tokenize(s)) Morph.fromKuromoji(m)];
    out.addAll(wordsFromMorphs(morphs));
  }

  for (final ch in text.runes.map(String.fromCharCode)) {
    if (ch == '、' || ch == '。' || ch == '\n' || ch == '\r') {
      flush();
      if (ch == '\r') continue;
      out.add(
        ch == '\n'
            ? CoreToken('\n', null, '\n', false, kind: TokenKind.space)
            : CoreToken(ch, null, punctMap[ch]!, false, kind: TokenKind.punct),
      );
    } else {
      run.write(ch);
    }
  }
  flush();
  return out;
}
