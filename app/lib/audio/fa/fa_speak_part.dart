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

/// Persian sentences longer than this are spoken in pieces (first sound sooner; next piece made while one plays).
const int faChunkMinChars = 140;

extension FaSpeech on VoiceService {
  Future<void> _speakFa(SpeakRequest r) async {
    if (state.value.key == r.key && state.value.loading) return;
    await stop();
    _prefetchGen++;
    final gen = ++_gen;
    _ttfs = Stopwatch()..start();
    lastTtfsMs = null;
    _last = r;
    state.value = Playback(key: r.key, loading: true);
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
      if (spec?.voice != null) return spec!.voice!;
      if (g == null || vs.any((v) => v.id == saved && v.gender == g)) return saved;
      return vs.firstWhere((v) => v.gender == g, orElse: () => vs.first).id;
    }
    final voice = switch (engine) {
      FaEngine.edge => online(kEdgeFaVoices, fp.edgeVoice),
      FaEngine.gemini => online(kGeminiFaVoices, fp.geminiVoice),
      _ => piper.id,
    };
    final rate = r.rate ?? prefs.rate;
    // whole sentences, normalised, with a map back to the words on screen (fa_speech.dart)
    final st = prepareFaSpeech(r.text);
    final text = st.spoken;
    if (text.isEmpty) {
      state.value = Playback(key: r.key, error: tr('متنی برای خواندن نیست.', '読む文がありません。'));
      return;
    }
    final pieces = text.length >= faChunkMinChars ? splitFaSentences(text) : [text];
    faRequestLog.add(List.of(pieces));
    final id = engine.name;
    // the first piece decides the engine: when the chosen one fails before any sound (Gemini quota, Edge offline /
    // timeout), the next natural-sounding engine reads the WHOLE text instead, labelled with a notice (never a
    // silent switch, never a switch half-way through): Gemini → Edge → Piper (offline voice, less natural);
    // Edge → Piper; Piper → Edge when online.
    final installedPiper = await isInstalled(piper) && piperPlatformSupported;
    final isOnline = faDeviceOnline?.call() ?? true;
    final chain = <FaEngine>[
      engine,
      if (engine == FaEngine.gemini && isOnline) FaEngine.edge,
      if (engine != FaEngine.piper && installedPiper) FaEngine.piper,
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
      final v = e == engine ? voice : switch (e) { FaEngine.edge => online(kEdgeFaVoices, fp.edgeVoice), FaEngine.gemini => online(kGeminiFaVoices, fp.geminiVoice), _ => piper.id };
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
    Future<_Piece> next = Future.value(first);
    var start = 0;
    for (var i = 0; i < pieces.length; i++) {
      _Piece a;
      try {
        a = await next;
      } catch (e) {
        if (gen != _gen) return;
        final what = tr('پخش از «${pieces[i].trim()}» به بعد: ', '「${pieces[i].trim()}」から先：');
        state.value = Playback(key: r.key, engine: used.name, error: '$what${_faError(used, e)}');
        return;
      }
      if (gen != _gen) return;
      if (i + 1 < pieces.length) next = makeWith(used, usedVoice, pieces[i + 1]); // made while this piece plays
      // word-level karaoke: Edge's own word timings for this piece, else a syllable estimate over its duration
      final durMs = a.mp3 ? a.bytes.length * 8 ~/ 48 : decodeWavDurationMs(a.bytes);
      final times = faWordTimes(st, start, start + pieces[i].length, durMs, edgeWords: a.moras);
      a = a.withFaWords([for (final (w, s0, e0) in times) (st.words[w].origStart, st.words[w].origEnd, s0, e0)]);
      await _playPiece(gen, r, a, start, pieces[i].length, i);
      if (gen != _gen) return;
      start += pieces[i].length;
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

  Future<_Piece> _faPiece(String text, FaEngine engine, String voice, String emotion, double rate, PiperVoice piper) async {
    final key = audioKey(['fa', engine.name, voice, emotion, rate, if (engine == FaEngine.edge && prefs.pitch != 0) 'pitch:${prefs.pitch}', text]);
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
    final j = await a.ttsNeural({'text': text, 'voice': voice, 'rate': edgeRatePercent(rate), if (prefs.pitch != 0) 'pitch': (prefs.pitch * 15).round(), 'boundaries': true});
    return (base64Decode(j['audio_b64'] as String), faWordsFromJson(j['words']));
  }

  Future<Uint8List> _faGemini(String text, String voice, String emotion) async {
    final a = api;
    if (a == null) throw StateError(tr('سرور برنامه تنظیم نشده است.', 'アプリのサーバーが設定されていません。'));
    final j = await a.tts({'text': text, 'voice': voice, 'style': kFaEmotionStyle[emotion] ?? '', 'model': kFaGeminiModel, 'lang': 'fa'});
    return base64Decode(j['audio_b64'] as String);
  }
}
