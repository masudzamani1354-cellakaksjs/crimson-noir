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

/// Engine of each Persian utterance (tests: one utterance = one engine).
@visibleForTesting
final List<String> faEngineLog = [];

/// Test seams: Piper's "installed?" and synthesis (the native engine only exists on a phone/desktop build).
@visibleForTesting
Future<bool> Function(PiperVoice v)? faPiperInstalledOverride;
@visibleForTesting
Future<Uint8List> Function(String text, PiperVoice v, {double speed})? faPiperSynthOverride;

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
    final rate = r.rate ?? (prefs.slow ? 0.72 : 1.0);
    final text = normalizeFaForTts(r.text);
    if (text.isEmpty) {
      state.value = Playback(key: r.key, error: tr('متنی برای خواندن نیست.', '読む文がありません。'));
      return;
    }
    final pieces = text.length >= faChunkMinChars ? splitFaSentences(text) : [text];
    final id = engine.name;
    faEngineLog
      ..clear()
      ..add(id);
    Future<_Piece> make(String t) {
      final f = _faPiece(t, engine, voice, emotion, rate, piper);
      unawaited(f.then((_) {}, onError: (_) {})); // a piece made ahead and then cancelled never crashes
      return f;
    }
    var next = make(pieces.first);
    var start = 0;
    for (var i = 0; i < pieces.length; i++) {
      _Piece a;
      try {
        a = await next;
      } catch (e) {
        if (gen != _gen) return;
        final what = i == 0 ? '' : tr('پخش از «${pieces[i].trim()}» به بعد: ', '「${pieces[i].trim()}」から先：');
        state.value = Playback(key: r.key, engine: id, error: '$what${_faError(engine, e)}');
        return;
      }
      if (gen != _gen) return;
      if (i + 1 < pieces.length) next = make(pieces[i + 1]); // made while this piece plays
      await _playPiece(gen, r, a, start, pieces[i].length, i);
      if (gen != _gen) return;
      start += pieces[i].length;
    }
    if (gen == _gen) unawaited(prefs.count(id));
  }

  String _faError(FaEngine e, Object err) {
    final m = err is ApiException ? err.displayFa : err is StateError ? err.message : '$err';
    final name = switch (e) { FaEngine.piper => tr('Piper (آفلاین)', 'Piper（オフライン）'), FaEngine.edge => 'Edge', FaEngine.gemini => 'Gemini', _ => '' };
    return tr('صدای فارسی $name: $m — صدای دیگری جایش پخش نشد.', 'ペルシア語の声 $name：$m — 代わりに別の声で流すことはしませんでした。');
  }

  Future<_Piece> _faPiece(String text, FaEngine engine, String voice, String emotion, double rate, PiperVoice piper) async {
    final key = audioKey(['fa', engine.name, voice, emotion, rate, text]);
    final mem = memCache.get(key);
    final mp3 = engine == FaEngine.edge;
    if (mem != null) return _Piece(mem.wav, const [], engine.name, mp3: mp3, rate: engine == FaEngine.gemini ? rate : 1.0);
    final dirName = switch (engine) { FaEngine.edge => 'edge', FaEngine.gemini => 'tts', _ => 'fa_piper' };
    final dir = Directory(p.join((await getTemporaryDirectory()).path, dirName));
    final f = File(p.join(dir.path, '$key.${mp3 ? 'mp3' : 'wav'}'));
    Uint8List bytes;
    if (f.existsSync()) {
      bytes = await f.readAsBytes();
    } else {
      bytes = switch (engine) {
        FaEngine.edge => await _faEdge(text, voice, rate).timeout(const Duration(seconds: 12)),
        FaEngine.gemini => await _faGemini(text, voice, emotion).timeout(const Duration(seconds: 40)),
        _ => await (faPiperSynthOverride ?? PiperDevice.instance.synth)(text, piper, speed: rate),
      };
      unawaited(() async {
        try {
          if (!dir.existsSync()) dir.createSync(recursive: true);
          await f.writeAsBytes(bytes);
          _pruneOnline(dir);
        } catch (_) {}
      }());
    }
    memCache.put(key, CachedAudio(bytes, const []));
    // Gemini has no speed control: «آهسته» slows the player (Edge/Piper make slow speech themselves)
    return _Piece(bytes, const [], engine.name, mp3: mp3, rate: engine == FaEngine.gemini ? rate : 1.0);
  }

  Future<Uint8List> _faEdge(String text, String voice, double rate) async {
    final Object? a = api;
    if (a is! NeuralVoiceApi) throw StateError(tr('سرور برنامه تنظیم نشده است.', 'アプリのサーバーが設定されていません。'));
    final j = await a.ttsNeural({'text': text, 'voice': voice, 'rate': ((rate - 1) * 100).round()});
    return base64Decode(j['audio_b64'] as String);
  }

  Future<Uint8List> _faGemini(String text, String voice, String emotion) async {
    final a = api;
    if (a == null) throw StateError(tr('سرور برنامه تنظیم نشده است.', 'アプリのサーバーが設定されていません。'));
    final j = await a.tts({'text': text, 'voice': voice, 'style': kFaEmotionStyle[emotion] ?? '', 'model': kFaGeminiModel, 'lang': 'fa'});
    return base64Decode(j['audio_b64'] as String);
  }
}
