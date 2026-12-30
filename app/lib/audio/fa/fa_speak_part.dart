// Persian speech inside VoiceService (same library, so it shares the player, the playback state, the caches and
// the cancel generation with Japanese). Rules:
//  • one engine per utterance, chosen before synthesis (fa_voices.dart resolveFaEngine); every piece of a long text
//    uses it; on failure the Persian error is shown and NOTHING else plays (no silent substitute);
//  • the engine (and voice, emotion, speed) is part of every cache key, and its name is shown on the button;
//  • the text is only normalized (fa_text.dart): no word is removed or softened;
//  • audio is made only when the user taps.
part of '../voice_service.dart';

/// A Persian request's own voice (picker preview): engine + voice + emotion, whatever the saved choice is.
class FaSpec {
  const FaSpec(this.engine, {this.voice, this.emotion = 'neutral', this.gender});

  /// A dialogue line: the user's own engine choice (and emotion), with a voice of this gender ('f' / 'm') where
  /// that engine has one (Edge Dilara/Farid, Gemini's two voices, an installed Piper voice).
  const FaSpec.speaker(String this.gender)
      : engine = FaEngine.auto,
        voice = null,
        emotion = '';
  final FaEngine engine;
  final String? voice;

  /// '' = the user's saved emotion.
  final String emotion;
  final String? gender;
}

/// The pieces of text each Persian utterance sent to its voice (tests: whole sentences, never word by word).
@visibleForTesting
final List<List<String>> faRequestLog = [];

/// Edge's word timings from JSON ([[text, startMs, endMs], …]); anything malformed is skipped.
List<(String, int, int)> faWordsFromJson(Object? j) => [
      if (j is List)
        for (final w in j)
          if (w is List && w.length >= 3 && w[0] is String && w[1] is num && w[2] is num) (w[0] as String, (w[1] as num).toInt(), (w[2] as num).toInt()),
    ];

/// Engine of each Persian utterance (tests: one utterance = one engine).
@visibleForTesting
final List<String> faEngineLog = [];

/// Test seams: Piper's "installed?" and synthesis (the native engine only exists on a phone/desktop build).
@visibleForTesting
Future<bool> Function(PiperVoice v)? faPiperInstalledOverride;
@visibleForTesting
Future<Uint8List> Function(String text, PiperVoice v, {double speed})? faPiperSynthOverride;

/// The app speed (0.5–2.0, «آهسته» = 0.72) → Edge's prosody rate in %. Halved below 1×: a voice slowed by a third
/// stretches its vowels and sounds robotic, a gentle −15% is still clearly slower and stays natural.
int edgeRatePercent(double rate) {
  final p = rate < 1 ? (rate - 1) * 55 : (rate - 1) * 100;
  return p.round().clamp(-30, 60);
}

/// Persian texts at least this long are spoken in sentence pieces (first sound sooner; the next pieces are made
/// while one plays and joined gaplessly when ready).
const int faChunkMinChars = 100;

/// How many pieces each play of the last Persian utterances joined into one sound (tests: gapless joining).
@visibleForTesting
final List<int> faPlayLog = [];

/// Requests being made right now, by cache key: a prefetch and the play that follows share one request.
final Map<String, Future<_Piece>> _faInflight = {};

class _FaPlan {
  _FaPlan({required this.engine, required this.voiceFor, required this.emotion, required this.rate, required this.piper, required this.st, required this.pieces, required this.installedPiper});
  final FaEngine engine;
  final String Function(FaEngine e) voiceFor;
  final String emotion;
  final double rate;
  final PiperVoice piper;
  final FaSpeechText st;
  final List<String> pieces;
  final bool installedPiper;
}

/// One piece being made: [piece] / [error] once [done] completes (never throws).
class _FaJob {
  _FaJob(Future<_Piece> f) {
    done = f.then((p) {
      piece = p;
    }, onError: (Object e) {
      error = e;
    });
  }
  late final Future<void> done;
  _Piece? piece;
  Object? error;
}

int _faDurMs(_Piece a) => a.mp3 ? a.bytes.length * 8 ~/ 48 : decodeWavDurationMs(a.bytes);

/// Joins consecutive pieces of one utterance (same engine, so same format) into one sound: MP3 frames back to back
/// (Edge: 24 kHz 48 kbit/s CBR), WAV samples back to back. Each piece's Persian word timings move by the length of
/// the audio before it, and each piece keeps its own karaoke segment ([charLens]: its length in the text), so the
/// highlight stays on the heard word. Used for Persian and Japanese long texts (no player restart between pieces).
_Piece joinPieces(List<_Piece> ps, List<int> charLens) {
  final a = ps.first;
  final words = <(int, int, int, int)>[];
  final segs = <(int, int, int, int, List<(String, int, int)>)>[];
  var off = 0, ch = 0;
  for (final (k, x) in ps.indexed) {
    for (final (s0, e0, t0, t1) in x.faWords) {
      words.add((s0, e0, t0 + off, t1 + off));
    }
    final d = _faDurMs(x);
    segs.add((off, ch, charLens[k], d, x.moras));
    off += d;
    ch += charLens[k];
  }
  Uint8List bytes;
  if (a.mp3) {
    final b = BytesBuilder(copy: false);
    for (final x in ps) {
      b.add(x.bytes);
    }
    bytes = b.toBytes();
  } else {
    final pcms = [for (final x in ps) decodeWav(x.bytes)];
    final n = pcms.fold<int>(0, (s, x) => s + x.samples.length);
    final out = Float32List(n);
    var o = 0;
    for (final x in pcms) {
      out.setAll(o, x.samples);
      o += x.samples.length;
    }
    bytes = encodeWav(Pcm(out, pcms.first.sampleRate));
  }
  return _Piece(bytes, const [], a.engine, mp3: a.mp3, rate: a.rate, src: a.src, fallback: a.fallback, faWords: words, segments: words.isEmpty ? segs : const []);
}

extension FaSpeech on VoiceService {
  /// Everything decided BEFORE synthesis for one Persian request: engine (one per utterance), voice, emotion,
  /// speed, the offline voice, the normalised text and its sentence pieces. Shared by [_speakFa] and [_faPrefetch]
  /// so a prefetched piece is exactly the one the play will ask for (same cache key).
  Future<_FaPlan?> _faPlan(SpeakRequest r) async {
    final fp = await FaVoicePrefs.load();
    final spec = r.fa;
    final g = spec?.gender;
    final emotion = (spec == null || spec.emotion.isEmpty) ? fp.emotion : spec.emotion;
    var piper = piperVoiceById(spec?.engine == FaEngine.piper ? spec?.voice : fp.piperVoice) ?? kPiperFaVoices.first;
    final isInstalled = faPiperInstalledOverride ?? PiperDevice.instance.installed;
    if (g != null && piper.gender != g) {
      // a speaker's line: an installed Piper voice of that gender if there is one, else the user's own Piper voice
      for (final v in faVoicesOfGender(g)) {
        if (await isInstalled(v)) {
          piper = v;
          break;
        }
      }
    }
    FaEngine engine;
    if (spec != null && spec.engine != FaEngine.auto) {
      engine = spec.engine;
    } else {
      // automatic: the user's own Piper pick or Haaniye → Ganji (never Amir unless the user picked it)
      if (g == null && spec?.engine != FaEngine.piper) {
        final have = <String>{
          for (final v in kPiperFaVoices)
            if (await isInstalled(v)) v.id,
        };
        final auto = autoPiperVoice(fp, have);
        if (auto != null) piper = auto;
      }
      final installed = await isInstalled(piper) && (piper.id != 'amir' || fp.piperVoiceChosen);
      engine = emotion != 'neutral' ? FaEngine.gemini : resolveFaEngine(fp, piperInstalled: installed);
    }
    String online(List<FaOnlineVoice> vs, String saved) {
      if (spec?.voice != null && vs.any((v) => v.id == spec!.voice)) return spec!.voice!;
      if (g == null || vs.any((v) => v.id == saved && v.gender == g)) return saved;
      return vs.firstWhere((v) => v.gender == g, orElse: () => vs.first).id;
    }
    String voiceFor(FaEngine e) => switch (e) {
          FaEngine.edge => online(kEdgeFaVoices, fp.edgeVoice),
          FaEngine.gemini => online(kGeminiFaVoices, fp.geminiVoice),
          _ => piper.id,
        };
    final st = prepareFaSpeech(r.text);
    if (st.spoken.isEmpty) return null;
    final pieces = st.spoken.length >= faChunkMinChars ? splitFaSentences(st.spoken) : [st.spoken];
    final installedPiper = await isInstalled(piper) && piperPlatformSupported;
    return _FaPlan(engine: engine, voiceFor: voiceFor, emotion: emotion, rate: r.rate ?? prefs.rate, piper: piper, st: st, pieces: pieces, installedPiper: installedPiper);
  }

  /// Makes the first pieces of [r] in the background (cache + in-flight sharing), so a play that follows (the next
  /// sentence of an AI answer, the next line of a dialogue) starts without waiting for the voice. Never throws,
  /// never plays, never switches engine.
  Future<void> _faPrefetch(SpeakRequest r, {int pieces = 2}) async {
    try {
      final plan = await _faPlan(r);
      if (plan == null) return;
      final e = plan.engine;
      // Gemini has a tiny free quota (3/min): it is never spent on something that may not be played
      if (e == FaEngine.gemini) return;
      for (final t in plan.pieces.take(pieces)) {
        await _faPiece(t, e, plan.voiceFor(e), 'neutral', plan.rate, plan.piper);
      }
    } catch (_) {
      /* best effort: the play itself reports errors */
    }
  }

  Future<void> _speakFa(SpeakRequest r) async {
    if (state.value.key == r.key && state.value.loading) return;
    await stop();
    _prefetchGen++;
    final gen = ++_gen;
    _ttfs = Stopwatch()..start();
    lastTtfsMs = null;
    _last = r;
    state.value = Playback(key: r.key, loading: true);
    final plan = await _faPlan(r);
    if (gen != _gen) return;
    if (plan == null) {
      state.value = Playback(key: r.key, error: tr('متنی برای خواندن نیست.', '読む文がありません。'));
      return;
    }
    final engine = plan.engine, emotion = plan.emotion, rate = plan.rate, piper = plan.piper, st = plan.st, pieces = plan.pieces;
    final voice = plan.voiceFor(engine);
    faRequestLog.add(List.of(pieces));
    final id = engine.name;
    // the first piece decides the engine: when the chosen one fails before any sound (Gemini quota, Edge offline /
    // timeout), the next natural-sounding engine reads the WHOLE text instead, labelled with a notice (never a
    // silent switch, never a switch half-way through): Gemini → Edge → Piper (offline voice, less natural);
    // Edge → Piper; Piper → Edge when online.
    final isOnline = faDeviceOnline?.call() ?? true;
    final chain = <FaEngine>[
      engine,
      if (engine == FaEngine.gemini && isOnline) FaEngine.edge,
      if (engine != FaEngine.piper && plan.installedPiper) FaEngine.piper,
      if (engine == FaEngine.piper && isOnline) FaEngine.edge,
    ];
    _notice = null;
    var used = engine;
    var usedVoice = voice;
    Future<_Piece> makeWith(FaEngine e, String v, String t) {
      final f = _faPiece(t, e, v, e == FaEngine.gemini ? emotion : 'neutral', rate, piper);
      unawaited(f.then((_) {}, onError: (_) {}));
      return f;
    }
    _Piece? first;
    Object? firstErr;
    for (final (k, e) in chain.indexed) {
      final v = e == engine ? voice : plan.voiceFor(e);
      try {
        first = await makeWith(e, v, pieces.first);
        used = e;
        usedVoice = v;
        if (k > 0) _notice = faFallbackNotice(engine, e, firstErr);
        break;
      } catch (err) {
        if (gen != _gen) return;
        firstErr ??= err;
      }
    }
    if (gen != _gen) return;
    if (first == null) {
      state.value = Playback(key: r.key, engine: id, error: _faError(engine, firstErr ?? StateError('?')));
      return;
    }
    faEngineLog
      ..clear()
      ..add(used.name);
    // every later piece is made AHEAD, several at once for Edge (a sentence takes ~0.7 s to make and ~3 s to say),
    // one at a time for Piper (one engine isolate) and Gemini (3 requests/minute), all by the first piece's engine
    final jobs = List<_FaJob?>.filled(pieces.length, null);
    jobs[0] = _FaJob(Future.value(first));
    final maxPar = used == FaEngine.edge ? 3 : 1;
    var nextIdx = 1, running = 0;
    void pump() {
      while (gen == _gen && running < maxPar && nextIdx < pieces.length) {
        final i = nextIdx++;
        running++;
        jobs[i] = _FaJob(makeWith(used, usedVoice, pieces[i]).whenComplete(() {
          running--;
          pump();
        }));
      }
    }

    pump();
    // word-level karaoke: Edge's own word timings for a piece, else a syllable estimate over its duration
    _Piece timed(_Piece a, int start, int i) {
      final durMs = _faDurMs(a);
      final times = faWordTimes(st, start, start + pieces[i].length, durMs, edgeWords: a.moras);
      return a.withFaWords([for (final (w, s0, e0) in times) (st.words[w].origStart, st.words[w].origEnd, s0, e0)]);
    }

    final starts = <int>[0];
    for (final pc in pieces) {
      starts.add(starts.last + pc.length);
    }
    var i = 0;
    while (i < pieces.length) {
      final job = jobs[i]!;
      await job.done;
      if (gen != _gen) return;
      var piece = job.piece;
      if (piece == null) {
        try {
          piece = await makeWith(used, usedVoice, pieces[i]); // one retry, same engine
        } catch (e) {
          if (gen != _gen) return;
          final what = tr('پخش از «${pieces[i].trim()}» به بعد: ', '「${pieces[i].trim()}」から先：');
          state.value = Playback(key: r.key, engine: used.name, error: '$what${_faError(used, e)}');
          return;
        }
        if (gen != _gen) return;
      }
      // gapless: the pieces after this one that are ALREADY made are joined to it and played as one sound (no
      // player restart between sentences). Nothing waits for a piece that is not ready yet.
      final group = <_Piece>[timed(piece, starts[i], i)];
      var j = i + 1;
      while (j < pieces.length && jobs[j]?.piece != null) {
        group.add(timed(jobs[j]!.piece!, starts[j], j));
        j++;
      }
      final a = group.length == 1 ? group.single : joinPieces(group, [for (var k = i; k < j; k++) pieces[k].length]);
      faPlayLog.add(j - i);
      await _playPiece(gen, r, a, starts[i], starts[j] - starts[i], i);
      if (gen != _gen) return;
      i = j;
    }
    if (gen == _gen) unawaited(prefs.count(used.name));
    _notice = null;
    return;
  }

  /// Why another voice read this item (shown with the «جایگزین» label).
  String faFallbackNotice(FaEngine wanted, FaEngine used, Object? err) {
    final why = err is ApiException ? err.displayFa : (err == null ? '' : '$err');
    final u = switch (used) {
      FaEngine.piper => tr('صدای آفلاین (کمتر طبیعی)', 'オフラインの声（少し機械的）'),
      FaEngine.edge => tr('صدای آنلاین Edge', 'オンラインの声 Edge'),
      _ => 'Gemini',
    };
    final w = switch (wanted) { FaEngine.gemini => 'Gemini', FaEngine.edge => 'Edge', _ => tr('آفلاین', 'オフライン') };
    return tr('صدای $w این بار کار نکرد${why.isEmpty ? '' : ' ($why)'}؛ با $u خوانده شد.', '$w の声が使えなかったので${why.isEmpty ? '' : '（$why）'}、$u で読みました。');
  }

  String _faError(FaEngine e, Object err) {
    final m = err is ApiException ? err.displayFa : err is StateError ? err.message : '$err';
    final name = switch (e) { FaEngine.piper => tr('Piper (آفلاین)', 'Piper（オフライン）'), FaEngine.edge => 'Edge', FaEngine.gemini => 'Gemini', _ => '' };
    return tr('صدای فارسی $name: $m — صدای دیگری جایش پخش نشد.', 'ペルシア語の声 $name：$m — 代わりに別の声で流すことはしませんでした。');
  }

  Future<_Piece> _faPiece(String text, FaEngine engine, String voice, String emotion, double rate, PiperVoice piper) {
    // the Persian voices are spoken as designed: no pitch shift (an altered pitch made the Iranian voice sound
    // foreign); only the speed setting applies
    final key = audioKey(['fa', engine.name, voice, emotion, rate, text]);
    final mem = memCache.get(key);
    final mp3 = engine == FaEngine.edge;
    if (mem != null) return Future.value(_Piece(mem.wav, mem.moras, engine.name, mp3: mp3, rate: engine == FaEngine.gemini ? rate : 1.0));
    final running = _faInflight[key];
    if (running != null) return running;
    final f = _faPieceMake(key, text, engine, voice, emotion, rate, piper);
    _faInflight[key] = f;
    f.whenComplete(() => _faInflight.remove(key)).ignore();
    return f;
  }

  Future<_Piece> _faPieceMake(String key, String text, FaEngine engine, String voice, String emotion, double rate, PiperVoice piper) async {
    final mem = memCache.get(key);
    final mp3 = engine == FaEngine.edge;
    if (mem != null) return _Piece(mem.wav, mem.moras, engine.name, mp3: mp3, rate: engine == FaEngine.gemini ? rate : 1.0);
    final dirName = switch (engine) { FaEngine.edge => 'edge', FaEngine.gemini => 'tts', _ => 'fa_piper' };
    final dir = Directory(p.join((await getTemporaryDirectory()).path, dirName));
    final f = File(p.join(dir.path, '$key.${mp3 ? 'mp3' : 'wav'}'));
    // Edge's word timings live next to the MP3 (karaoke after a restart / offline replay)
    final wf = File(p.join(dir.path, '$key.words.json'));
    Uint8List bytes;
    var words = const <(String, int, int)>[];
    if (f.existsSync()) {
      bytes = await f.readAsBytes();
      if (mp3 && wf.existsSync()) {
        try {
          words = faWordsFromJson(jsonDecode(await wf.readAsString()));
        } catch (_) {}
      }
    } else {
      switch (engine) {
        case FaEngine.edge:
          final (b, w) = await _faEdge(text, voice, rate).timeout(const Duration(seconds: 12));
          bytes = b;
          words = w;
        case FaEngine.gemini:
          bytes = await _faGemini(text, voice, emotion).timeout(const Duration(seconds: 40));
        default:
          bytes = await (faPiperSynthOverride ?? PiperDevice.instance.synth)(text, piper, speed: rate);
      }
      final w0 = words;
      unawaited(() async {
        try {
          if (!dir.existsSync()) dir.createSync(recursive: true);
          await f.writeAsBytes(bytes);
          if (w0.isNotEmpty) await wf.writeAsString(jsonEncode([for (final (t, a, b) in w0) [t, a, b]]));
          _pruneOnline(dir);
        } catch (_) {}
      }());
    }
    memCache.put(key, CachedAudio(bytes, words));
    // Gemini has no speed control: «آهسته» slows the player (Edge/Piper make slow speech themselves)
    return _Piece(bytes, words, engine.name, mp3: mp3, rate: engine == FaEngine.gemini ? rate : 1.0);
  }

  /// One Edge request for the whole sentence(s) [text] (never per word); asks for Edge's word timings (backend
  /// ≥ 1.7.6 returns them, an older one ignores the flag → syllable estimate).
  Future<(Uint8List, List<(String, int, int)>)> _faEdge(String text, String voice, double rate) async {
    final Object? a = api;
    if (a is! NeuralVoiceApi) throw StateError(tr('سرور برنامه تنظیم نشده است.', 'アプリのサーバーが設定されていません。'));
    final j = await a.ttsNeural({'text': text, 'voice': voice, 'rate': edgeRatePercent(rate), 'boundaries': true});
    return (base64Decode(j['audio_b64'] as String), faWordsFromJson(j['words']));
  }

  Future<Uint8List> _faGemini(String text, String voice, String emotion) async {
    final a = api;
    if (a == null) throw StateError(tr('سرور برنامه تنظیم نشده است.', 'アプリのサーバーが設定されていません。'));
    final j = await a.tts({'text': text, 'voice': voice, 'style': kFaEmotionStyle[emotion] ?? '', 'model': kFaGeminiModel, 'lang': 'fa'});
    return base64Decode(j['audio_b64'] as String);
  }
}
