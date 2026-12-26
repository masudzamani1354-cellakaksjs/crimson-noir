// One place that speaks Japanese (and English): bundled clips → on-device VOICEVOX → Gemini TTS → phone TTS,
// with repeat, loop, slow mode, effects, karaoke timing and the «صدای جایگزین» fallback flag.
// Persian is NEVER spoken: requests containing Persian/Arabic script are refused here.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/api/api_client.dart';
import 'audio_cache.dart';
import 'dsp/effects.dart';
import 'dsp/wav.dart';
import 'engines/voicevox_device.dart';
import 'engines/voicevox_ffi.dart';
import 'engines/world_morph.dart';
import 'voice_catalog.dart';
import 'voice_descriptions.dart';
import 'voice_models.dart';
import 'voice_policy.dart';
import 'voice_prefs.dart';

final RegExp _persian = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

class SpeakRequest {
  SpeakRequest(this.text, {this.lang = 'ja', this.clipId, this.voice, String? key, this.clipSlotSuffix = false, this.pack, this.character = false, this.neural})
      : key = key ?? text;

  /// Speak with exactly this online neural voice (picker preview), whatever the app-wide choice is.
  final String? neural;

  /// Speak with exactly this downloaded on-device voice (picker preview), whatever the app-wide choice is.
  final PackVoice? pack;

  /// A story character's own voice (dialogues) or a catalog-voice preview: the app-wide on-device voice
  /// ([VoicePrefs.packVoice]) does not replace it.
  final bool character;

  /// Japanese (or English) text. Never Persian.
  final String text;
  final String lang;

  /// Bundled clip id ('dl.cafe_order.00', 'gr.N5-001.ex0', 'kana.あ'); with [clipSlotSuffix] the voice's slot is
  /// appended ('pb.airport.00' + '.f_young').
  final String? clipId;
  final bool clipSlotSuffix;
  final VoiceSelection? voice;

  /// Identity used by karaoke widgets to know they are the one playing.
  final String key;
}

class Playback {
  const Playback({this.key, this.playing = false, this.loading = false, this.posMs = 0, this.durMs = 0, this.moras = const [], this.charPos = -1, this.engine = '', this.fallback = false, this.error});
  final String? key;
  final bool playing;
  final bool loading;
  final int posMs;
  final int durMs;
  final List<(String, int, int)> moras;

  /// Phone TTS progress (character offset), -1 when unknown.
  final int charPos;
  final String engine;
  final bool fallback;
  final String? error;

  Playback copyWith({bool? playing, bool? loading, int? posMs, int? durMs, List<(String, int, int)>? moras, int? charPos, String? engine, bool? fallback, String? error}) => Playback(
    key: key,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    posMs: posMs ?? this.posMs,
    durMs: durMs ?? this.durMs,
    moras: moras ?? this.moras,
    charPos: charPos ?? this.charPos,
    engine: engine ?? this.engine,
    fallback: fallback ?? this.fallback,
    error: error,
  );
}

class ClipInfo {
  ClipInfo(this.asset, this.moras, this.ms, this.slot, this.emotion, this.effect);
  final String asset;
  final List<(String, int, int)> moras;
  final int ms;
  final String slot;
  final String emotion;
  final String? effect;
}

/// Bundled clips: assets/audio/index_*.json written by data/voice/gen_audio.py.
class ClipLibrary {
  final Map<String, ClipInfo> _m = {};
  bool _loaded = false;

  Future<void> load([AssetBundle? bundle]) async {
    if (_loaded) return;
    final b = bundle ?? rootBundle;
    for (final name in const ['kana', 'phrasebook', 'dialogues', 'grammar', 'preview']) {
      try {
        final j = jsonDecode(await b.loadString('assets/audio/index_$name.json')) as Map<String, dynamic>;
        for (final e in j.entries) {
          final v = (e.value as Map).cast<String, dynamic>();
          _m[e.key] = ClipInfo(
            'audio/${v['file']}',
            [for (final m in v['moras'] as List) ((m as List)[0] as String, (m[1] as num).toInt(), (m[2] as num).toInt())],
            (v['ms'] as num?)?.toInt() ?? 0,
            v['slot'] as String? ?? '',
            v['emotion'] as String? ?? 'neutral',
            v['effect'] as String?,
          );
        }
      } catch (_) {
        /* an index may be missing in a partial build */
      }
    }
    _loaded = true;
  }

  ClipInfo? operator [](String id) => _m[id];
  int get length => _m.length;
}

const Map<String, String> _geminiStyle = {
  'neutral': 'natural, clear',
  'happy': 'happy, cheerful',
  'playful': 'playful, flirty, cute',
  'shy': 'shy, hesitant, soft',
  'angry': 'angry, harsh',
  'scared': 'scared, trembling',
  'whisper': 'whispering',
  'sultry': 'low, sultry, teasing',
  'sad': 'sad, on the verge of tears',
  'excited': 'very excited, energetic',
  'surprised': 'surprised',
  'sarcastic': 'sarcastic, mocking',
  'tired': 'tired, sleepy',
  'cold': 'cold, serious, flat',
  'tsundere': 'tsundere: annoyed but secretly pleased',
  'tipsy': 'tipsy, slurred, giggly',
  'nervous': 'nervous, anxious',
  'smug': 'smug, self-satisfied',
};

class VoiceService extends ChangeNotifier {
  VoiceService({required this.prefs, required this.catalog, this.api, AudioPlayer? player, FlutterTts? tts, ClipLibrary? clips})
      : _player = player,
        _tts = tts,
        clips = clips ?? ClipLibrary();

  final VoicePrefs prefs;
  final VoiceCatalog catalog;
  final VoiceApi? api;
  final ClipLibrary clips;
  AudioPlayer? _player;
  FlutterTts? _tts;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<void>? _doneSub;

  static VoiceService? _instance;
  static VoiceService? get maybe => _instance;
  static VoiceService get I => _instance ?? (throw StateError('VoiceService not initialised'));
  static set instance(VoiceService? v) => _instance = v;

  final ValueNotifier<Playback> state = ValueNotifier(const Playback());

  /// Test seam: replaces the on-device VOICEVOX call (the native engine only exists on a phone).
  @visibleForTesting
  Future<VvResult> Function(String text, VoiceSlot slot, String emotion, double rate)? deviceSynthOverride;

  /// Test seam for the app-wide on-device voice (a style of a downloaded model).
  @visibleForTesting
  Future<VvResult> Function(String text, PackVoice voice, String emotion, double rate)? packSynthOverride;
  /// Test seam: replaces the native engine call inside the cached synthesis (keeps the caches in the path).
  @visibleForTesting
  Future<VvResult> Function(String text, int style, String vvm, VvProsody pr)? engineTtsOverride;

  /// Test seam: whether the on-device engine is already running with the model loaded.
  @visibleForTesting
  bool Function(String vvm)? engineWarmOverride;

  /// Final audio (effects applied) of recent plays, keyed by voice + text + prosody + effects.
  final AudioLru memCache = AudioLru();
  DiskAudioCache? _disk;

  /// Time to first sound of the last play (speak() → player start), for logs and tests.
  int? lastTtfsMs;
  Stopwatch? _ttfs;

  /// Max wait for an online voice before falling back to the next engine (the user's target: first sound within
  /// about 1 s for a word and at most 5 s for a sentence, so an online voice gets 4 s, then the phone's engines).
  Duration onlineTimeout = const Duration(seconds: 4);

  SpeakRequest? _last;
  int _gen = 0;
  bool? _deviceShipped;
  int _prefetchGen = 0;

  static Future<VoiceService> init({VoiceApi? api}) async {
    final s = VoiceService(prefs: await VoicePrefs.load(), catalog: await VoiceCatalog.load(), api: api);
    await s.clips.load();
    await VoiceDescriptions.load();
    _instance = s;
    // keep the chosen on-device voice warm: load the engine + model now and whenever the voice changes
    s.prefs.addListener(s._onPrefs);
    unawaited(s.warmUp());
    return s;
  }

  PackVoice? _warmed;
  void _onPrefs() {
    if (prefs.packVoice != _warmed) unawaited(warmUp());
  }

  bool _engineWarm(String vvm) => engineWarmOverride?.call(vvm) ?? VoicevoxDevice.instance.modelWarm(vvm);

  /// Starts the on-device engine and loads the chosen voice's model in its background isolate (no-op without
  /// a downloaded voice or the engine). Never throws.
  Future<void> warmUp() async {
    final pack = prefs.packVoice;
    _warmed = pack;
    if (pack == null || !prefs.onDevice) return;
    try {
      _deviceShipped ??= await VoicevoxDevice.instance.shipped();
      if (_deviceShipped != true) return;
      if (!(await VoicevoxDevice.instance.installedModels()).contains(pack.vvm)) return;
      final sw = Stopwatch()..start();
      await VoicevoxDevice.instance.preload(pack.vvm);
      debugPrint('[voice] warm-up ${pack.vvm}: ${sw.elapsedMilliseconds} ms');
    } catch (e) {
      debugPrint('[voice] warm-up failed: $e');
    }
  }

  Future<DiskAudioCache?> _diskCache() async {
    if (_disk != null) return _disk;
    try {
      return _disk = DiskAudioCache(Directory(p.join((await getTemporaryDirectory()).path, 'vv')));
    } catch (_) {
      return null;
    }
  }

  List<String> _fxChain(VoiceSelection sel, VoiceSlot? slot) => [
    if (slot?.dsp != null) 'emotion:${slot!.dsp}',
    if (catalog.emotionDsp[sel.emotion] != null && sel.effect == 'none') 'emotion:${catalog.emotionDsp[sel.emotion]}',
    if (sel.effect != 'none') sel.effect,
  ];

  String _packKey(String text, PackVoice v, VoiceSelection sel, double rate) {
    final m = v == prefs.packVoice ? prefs.packMix : null;
    return audioKey(['pack', v.vvm, v.style, text, sel.emotion, sel.effect, rate, ..._fxChain(sel, null), if (m != null) 'mix:${m.voice.id}@${m.rate}']);
  }

  bool? _worldShipped;

  /// Test hook: whether the WORLD library (style blend) is in this build.
  Future<bool> Function()? worldShippedOverride;

  /// Test hook for the blend synthesis (base voice, blended style, rate, emotion, speech rate).
  Future<VvResult> Function(String text, PackVoice voice, PackMix mix, String emotion, double rate)? mixSynthOverride;

  /// True when this build carries libcn_world.so (CI marker assets/voicevox/world.txt).
  Future<bool> worldAvailable() async => await worldShippedOverride?.call() ?? (_worldShipped ??= await VoicevoxDevice.instance.worldShipped());

  /// The «ترکیب دو حالت» blend that applies to [pack]: only the app-wide voice, only a second style of the same
  /// speaker that may be blended (world_morph.dart canMixStyles, voice_policy.dart), only when the library is here.
  Future<PackMix?> activeMix(PackVoice pack) async {
    final m = prefs.packMix;
    if (m == null || pack != prefs.packVoice) return null;
    if (!canMixStyles(pack.speaker, pack.styleName, m.voice.styleName)) return null;
    if (!styleAllowed(pack.speaker, m.voice.styleName)) return null;
    return await worldAvailable() ? m : null;
  }

  /// Synthesis in a downloaded voice: the emotion preset (never a seductive one on a speaker that is not an
  /// official adult, voice_policy.dart), and the style blend when one is set.
  Future<VvResult> _packSynth(String text, PackVoice pack, String emotion, double rate) async {
    final emo = emotionAllowed(pack.speaker, emotion) ? emotion : 'neutral';
    final mix = await activeMix(pack);
    if (mix != null) return (mixSynthOverride ?? _vvMix)(text, pack, mix, emo, rate);
    return (packSynthOverride ?? _vvPack)(text, pack, emo, rate);
  }

  /// Synthesises [texts] in the chosen on-device voice in the background, so tapping them later starts at
  /// once (kana grid, visible items). Sequential, lowest priority (waits while something is loading), stops
  /// when a newer prefetch starts. No-op without a downloaded voice.
  Future<int> prefetch(Iterable<String> texts) async {
    final pack = prefs.packVoice;
    if (pack == null || !prefs.onDevice) return 0;
    final my = ++_prefetchGen;
    final sel = prefs.selection;
    final rate = prefs.slow ? 0.72 : 1.0;
    var made = 0;
    for (final t in texts) {
      if (my != _prefetchGen) break;
      if (t.trim().isEmpty || _persian.hasMatch(t)) continue;
      final key = _packKey(t, pack, sel, rate);
      if (memCache.contains(key)) continue;
      while (state.value.loading && my == _prefetchGen) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      try {
        final res = await _packSynth(t, pack, sel.emotion, rate);
        await _finalAudio(key, res.wav, res.moras, sel, null);
        made++;
      } catch (_) {
        break; // engine not available: stop quietly
      }
    }
    return made;
  }

  /// Applies the effect chain once and keeps the result in the memory cache.
  Future<CachedAudio> _finalAudio(String key, Uint8List wav, List<(String, int, int)> moras0, VoiceSelection sel, VoiceSlot? slot) async {
    final chain = _fxChain(sel, slot);
    var bytes = wav;
    var moras = moras0;
    if (chain.isNotEmpty) {
      bytes = await compute(_applyChain, (bytes, chain));
      moras = scaleMoras(moras, effectTimeScale(chain));
    }
    final a = CachedAudio(bytes, moras);
    memCache.put(key, a);
    return a;
  }

  AudioPlayer get player => _player ??= AudioPlayer();

  bool isPlaying(String key) => state.value.key == key && (state.value.playing || state.value.loading);

  Future<void> stop() async {
    _gen++;
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
    state.value = Playback(key: state.value.key, engine: state.value.engine, fallback: state.value.fallback);
  }

  Future<void> repeat() async {
    final l = _last;
    if (l != null) await speak(l);
  }

  /// Toggle: tapping the playing item stops it.
  Future<void> toggle(SpeakRequest r) async {
    if (isPlaying(r.key)) return stop();
    return speak(r);
  }

  Future<void> speak(SpeakRequest r) async {
    if (_persian.hasMatch(r.text)) {
      // Persian is text-only by the user's rule.
      state.value = Playback(key: r.key, error: 'متن فارسی خوانده نمی‌شود.');
      return;
    }
    if (state.value.key == r.key && state.value.loading) return; // never start the same item twice
    await stop();
    _prefetchGen++; // a user play outranks background prefetch
    final gen = ++_gen;
    _ttfs = Stopwatch()..start();
    lastTtfsMs = null;
    _last = r;
    final sel = r.voice ?? prefs.selection;
    final slot = catalog.slot(sel.slot);
    state.value = Playback(key: r.key, loading: true);
    final rate = prefs.slow ? 0.72 : 1.0;
    final engine = prefs.engineFor(slot.id);
    final errors = <String>[];

    // Long text: split at sentence punctuation and newlines; the first piece is synthesised and played at once
    // and piece n+1 is made while piece n plays. The pieces join back to exactly the text (nothing dropped).
    // A bundled clip of the whole item still wins (instant).
    final hasClip = r.clipId != null && engine == VoiceEngine.auto && (clips[r.clipSlotSuffix ? '${r.clipId}.${slot.id}' : r.clipId!] != null);
    final chunks = r.lang == 'ja' && !hasClip && r.text.length >= chunkMinChars ? splitSpeechChunks(r.text) : const <String>[];
    if (chunks.length > 1) {
      final done = await _speakChunked(gen, r, chunks, sel, slot, rate, engine);
      if (done || gen != _gen) return;
    }

    // -1) «صداهای طبیعی‌تر» online (Edge neural via the backend; unofficial): cached, short timeout, and on any
    //     failure the normal chain below plays the same text
    final neural = r.neural ?? (r.character || r.pack != null ? null : prefs.neuralVoice);
    if (neural != null && r.lang == 'ja' && api is NeuralVoiceApi) {
      try {
        final mp3 = await _neural(r.text, neural, rate).timeout(onlineTimeout);
        if (gen != _gen) return;
        await _playMp3(gen, r, mp3, 'edge');
        unawaited(prefs.count('edge'));
        return;
      } catch (e) {
        if (gen != _gen) return;
        errors.add('Edge: $e');
      }
    }

    // 0) the app-wide on-device voice from a downloaded model (or the one being previewed): synthesised on the
    //    phone (cached) INSTEAD of the bundled clip, so the chosen voice is heard everywhere.
    final pack = r.pack ?? (r.character ? null : prefs.packVoice);
    if (pack != null && r.lang == 'ja' && (r.pack != null || prefs.onDevice)) {
      final key = _packKey(r.text, pack, sel, rate);
      final hit = memCache.get(key);
      if (hit != null) {
        await _playFinal(gen, r, hit, 'voicevox', fallback: false);
        unawaited(prefs.count('voicevox'));
        return;
      }
      // cold engine + a bundled kana clip: play the clip NOW, make the chosen voice ready for the next tap
      final coldClip = r.clipId != null && r.pack == null && !_engineWarm(pack.vvm) ? clips[r.clipId!] : null;
      if (coldClip != null) {
        unawaited(prefs.count('clip'));
        await _playAsset(gen, r, coldClip, rate, 'clip', fallback: true);
        unawaited(warmUp().then((_) => prefetch([r.text])));
        return;
      }
      try {
        final res = await _packSynth(r.text, pack, sel.emotion, rate);
        if (gen != _gen) return;
        final a = await _finalAudio(key, res.wav, res.moras, sel, null);
        if (gen != _gen) return;
        await _playFinal(gen, r, a, 'voicevox', fallback: false);
        unawaited(prefs.count('voicevox'));
        return;
      } catch (e) {
        errors.add('VOICEVOX (${pack.speaker}): $e');
      }
    }

    // 1) bundled clip in this exact voice (no extra effect requested)
    ClipInfo? clip;
    if (r.clipId != null) {
      final id = r.clipSlotSuffix ? '${r.clipId}.${slot.id}' : r.clipId!;
      final c = clips[id];
      final sameVoice = c != null && (r.clipSlotSuffix || r.voice == null || (c.slot == slot.id && c.emotion == sel.emotion));
      if (c != null && sameVoice && (sel.effect == 'none' || c.effect != null)) clip = c;
    }
    if (clip != null && engine == VoiceEngine.auto) {
      unawaited(prefs.count('clip'));
      await _playAsset(gen, r, clip, rate, 'clip', fallback: pack != null);
      return;
    }

    // 2) synthesis: on-device VOICEVOX / Gemini, by the slot's engine choice
    if (r.lang == 'ja' && (engine == VoiceEngine.auto || engine == VoiceEngine.voicevox) && prefs.onDevice) {
      try {
        final res = await (deviceSynthOverride ?? _vvDevice)(r.text, slot, sel.emotion, rate);
        if (gen != _gen) return;
        await _playWav(gen, r, res.wav, res.moras, sel, slot, 'voicevox', fallback: false, applyFx: true);
        unawaited(prefs.count('voicevox'));
        return;
      } catch (e) {
        errors.add('VOICEVOX: $e');
      }
    }
    // auto: the lighter Gemini voice (≈100 texts/day free) before falling back to the phone's voice
    final gm = engine.geminiModel ?? (engine == VoiceEngine.auto ? 'gemini-3.8-flash-lite-tts' : null);
    if (gm != null && api != null) {
      try {
        final wav = await _gemini(r.text, slot, sel.emotion, gm, r.lang).timeout(onlineTimeout);
        if (gen != _gen) return;
        await _playWav(gen, r, wav, const [], sel, slot, 'gemini', fallback: false, applyFx: true, rate: rate);
        unawaited(prefs.count('gemini'));
        return;
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    // 3) a bundled clip of this content in another voice
    if (r.clipId != null) {
      final c = clip ?? clips[r.clipSlotSuffix ? '${r.clipId}.f_young' : r.clipId!] ?? clips['${r.clipId}.m_adult'];
      if (c != null) {
        unawaited(prefs.count('clip'));
        await _playAsset(gen, r, c, rate, 'clip', fallback: engine != VoiceEngine.auto || sel.effect != 'none');
        return;
      }
    }
    // 4) phone TTS (default ON) — also when the user picked it
    if (engine == VoiceEngine.phone || prefs.phoneFallback) {
      try {
        await _phone(gen, r, rate, fallback: engine != VoiceEngine.phone);
        unawaited(prefs.count(engine == VoiceEngine.phone ? 'phone' : 'fallback'));
        return;
      } catch (e) {
        errors.add('phone: $e');
      }
    }
    state.value = Playback(key: r.key, error: errors.isEmpty ? 'هیچ صدایی در دسترس نیست (صدای جایگزین خاموش است).' : 'پخش نشد: ${errors.join(' · ')}');
  }

  /// One piece of a long text, made by the first engine that answers, in the same order as [speak]: online
  /// neural (timeout) → the app-wide downloaded voice → the slot's on-device voice → Gemini (timeout).
  Future<_Piece> _synthPiece(String text, SpeakRequest r, VoiceSelection sel, VoiceSlot slot, double rate, VoiceEngine engine) async {
    final errors = <String>[];
    final neural = r.neural ?? (r.character || r.pack != null ? null : prefs.neuralVoice);
    if (neural != null && api is NeuralVoiceApi) {
      try {
        return _Piece(await _neural(text, neural, rate).timeout(onlineTimeout), const [], 'edge', mp3: true);
      } catch (e) {
        errors.add('Edge: $e');
      }
    }
    final pack = r.pack ?? (r.character ? null : prefs.packVoice);
    if (pack != null && (r.pack != null || prefs.onDevice)) {
      try {
        final key = _packKey(text, pack, sel, rate);
        final hit = memCache.get(key);
        if (hit != null) return _Piece(hit.wav, hit.moras, 'voicevox');
        final res = await _packSynth(text, pack, sel.emotion, rate);
        final a = await _finalAudio(key, res.wav, res.moras, sel, null);
        return _Piece(a.wav, a.moras, 'voicevox');
      } catch (e) {
        errors.add('VOICEVOX (${pack.speaker}): $e');
      }
    }
    if ((engine == VoiceEngine.auto || engine == VoiceEngine.voicevox) && prefs.onDevice) {
      try {
        final res = await (deviceSynthOverride ?? _vvDevice)(text, slot, sel.emotion, rate);
        final chain = _fxChain(sel, slot);
        var bytes = res.wav;
        var moras = res.moras;
        if (chain.isNotEmpty) {
          bytes = await compute(_applyChain, (bytes, chain));
          moras = scaleMoras(moras, effectTimeScale(chain));
        }
        return _Piece(bytes, moras, 'voicevox');
      } catch (e) {
        errors.add('VOICEVOX: $e');
      }
    }
    final gm = engine.geminiModel ?? (engine == VoiceEngine.auto ? 'gemini-3.8-flash-lite-tts' : null);
    if (gm != null && api != null) {
      try {
        final wav = await _gemini(text, slot, sel.emotion, gm, r.lang).timeout(onlineTimeout);
        final chain = _fxChain(sel, slot);
        return _Piece(chain.isEmpty ? wav : await compute(_applyChain, (wav, chain)), const [], 'gemini', rate: rate);
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    throw StateError(errors.isEmpty ? 'no engine' : errors.join(' · '));
  }

  /// Plays [chunks] one after another, making piece n+1 while piece n plays. Returns false when not even the
  /// first piece could be made (the caller then tries the clip / phone paths with the whole text). When a later
  /// piece fails, the phone's voice reads the rest of the exact text (or the error says where it stopped).
  Future<bool> _speakChunked(int gen, SpeakRequest r, List<String> chunks, VoiceSelection sel, VoiceSlot slot, double rate, VoiceEngine engine) async {
    Future<_Piece> make(int i) => _synthPiece(chunks[i], r, sel, slot, rate, engine);
    _Piece first;
    try {
      first = await make(0);
    } catch (_) {
      return false;
    }
    if (gen != _gen) return true;
    final starts = <int>[0];
    for (final c in chunks) {
      starts.add(starts.last + c.length);
    }
    Future<_Piece>? next = chunks.length > 1 ? make(1) : null;
    next?.ignore();
    var piece = first;
    for (var i = 0; i < chunks.length; i++) {
      if (gen != _gen) return true;
      chunkLog.add(chunks[i]);
      await _playPiece(gen, r, piece, starts[i], chunks[i].length, i);
      if (gen != _gen) return true;
      if (i + 1 >= chunks.length) break;
      final upcoming = next!;
      next = i + 2 < chunks.length ? make(i + 2) : null;
      next?.ignore();
      try {
        piece = await upcoming;
      } catch (e) {
        if (gen != _gen) return true;
        final rest = r.text.substring(starts[i + 1]);
        if (prefs.phoneFallback) {
          try {
            await _phone(gen, SpeakRequest(rest, lang: r.lang, key: r.key), rate, fallback: true);
            return true;
          } catch (_) {}
        }
        state.value = Playback(key: r.key, error: 'پخش از «${chunks[i + 1]}» به بعد ممکن نشد: $e');
        return true;
      }
    }
    if (gen == _gen && prefs.loop) {
      Future.delayed(const Duration(milliseconds: 450), () {
        if (gen == _gen) speak(r);
      });
    }
    return true;
  }

  /// Texts shorter than this are spoken in one piece (one call keeps the sentence's own intonation; a single
  /// sentence is fast enough). Longer texts are split (see [splitSpeechChunks]).
  int chunkMinChars = 40;

  /// Pieces of the last chunked play, in the order they were played (tests).
  @visibleForTesting
  final List<String> chunkLog = [];

  Future<void> _playPiece(int gen, SpeakRequest r, _Piece a, int charStart, int charLen, int index) async {
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_chunk_${gen % 4}_${index % 3}.${a.mp3 ? 'mp3' : 'wav'}'));
    await f.writeAsBytes(a.bytes);
    if (gen != _gen) return;
    final durMs = a.mp3 ? a.bytes.length * 8 ~/ 48 : decodeWavDurationMs(a.bytes);
    // karaoke: the highlight follows the character offset within the whole text
    state.value = Playback(key: r.key, loading: index == 0, playing: index > 0, durMs: durMs, charPos: charStart, engine: a.engine);
    await _posSub?.cancel();
    await _doneSub?.cancel();
    final finished = Completer<void>();
    _posSub = player.onPositionChanged.listen((d) {
      if (gen != _gen) return;
      final frac = durMs <= 0 ? 0.0 : (d.inMilliseconds / durMs).clamp(0.0, 0.999);
      state.value = state.value.copyWith(posMs: d.inMilliseconds, playing: true, loading: false, charPos: charStart + (frac * charLen).floor());
    });
    _doneSub = player.onPlayerComplete.listen((_) {
      if (!finished.isCompleted) finished.complete();
    });
    await player.setPlaybackRate(a.rate);
    _markFirstSound(a.engine);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
    // wait for the piece to end (or for a stop / a newer play)
    while (!finished.isCompleted && gen == _gen) {
      await Future.any([finished.future, Future<void>.delayed(const Duration(milliseconds: 100))]);
    }
    if (gen == _gen) state.value = state.value.copyWith(playing: false);
  }

  Future<VvResult> _vvDevice(String text, VoiceSlot slot, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError('این نسخه موتور روی گوشی ندارد');
    final installed = await VoicevoxDevice.instance.installedModels();
    var e = slot.emotion(emotion);
    var style = e.style;
    var vvm = e.vvm;
    var prosody = VvProsody(speed: e.speed * rate, pitch: e.pitch, intonation: e.intonation, volume: e.volume, pause: e.pause);
    if (!installed.contains(vvm)) {
      final base = slot.emotion('neutral');
      if (installed.contains(base.vvm)) {
        // emotion's own style is in a model that is not on the phone: base style + full prosody preset
        style = slot.baseStyle;
        vvm = base.vvm;
      } else {
        // the character is not on the phone at all: nearest bundled voice of the same gender, pitched for age
        final alt = _nearestInstalled(slot, installed);
        if (alt == null) throw StateError('مدل صدای ${slot.speaker} روی گوشی نیست');
        final ae = alt.emotion(emotion);
        style = installed.contains(ae.vvm) ? ae.style : alt.baseStyle;
        vvm = installed.contains(ae.vvm) ? ae.vvm : alt.emotion('neutral').vvm;
        prosody = VvProsody(speed: e.speed * rate * (slot.age == 'elder' ? 0.9 : 1), pitch: e.pitch + _agePitch(slot.age), intonation: e.intonation, volume: e.volume, pause: e.pause);
      }
    }
    return _cachedTts(text, style, vvm, prosody);
  }

  /// On-device synthesis with a downloaded model's style; the emotion's prosody comes from the narrator slot (the
  /// catalog's full presets on a plain voice), its DSP is added in [_playWav].
  Future<VvResult> _vvPack(String text, PackVoice v, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError('این نسخه موتور روی گوشی ندارد');
    final installed = await VoicevoxDevice.instance.installedModels();
    if (!installed.contains(v.vvm)) throw StateError('مدل ${v.vvm} روی گوشی نیست');
    return _cachedTts(text, v.style, v.vvm, _packProsody(emotion, rate));
  }

  /// The emotion's prosody for a downloaded voice: the narrator slot's full preset relative to its neutral.
  VvProsody _packProsody(String emotion, double rate) {
    final base = catalog.slots.any((s) => s.id == 'narrator') ? catalog.slot('narrator') : catalog.slots.first;
    final e = base.emotion(emotion), n = base.emotion('neutral');
    return VvProsody(
      speed: (e.speed / n.speed) * rate,
      pitch: e.pitch - n.pitch,
      intonation: e.intonation / n.intonation,
      volume: e.volume / n.volume,
      pause: e.pause,
    );
  }

  /// «ترکیب دو حالت»: both styles from one AudioQuery, morphed with WORLD on the phone (disk-cached like [_cachedTts]).
  Future<VvResult> _vvMix(String text, PackVoice v, PackMix m, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError('این نسخه موتور روی گوشی ندارد');
    final installed = await VoicevoxDevice.instance.installedModels();
    if (!installed.contains(v.vvm)) throw StateError('مدل ${v.vvm} روی گوشی نیست');
    if (!installed.contains(m.voice.vvm)) throw StateError('مدل ${m.voice.vvm} روی گوشی نیست');
    final pr = _packProsody(emotion, rate);
    final disk = await _diskCache();
    final key = audioKey(['mix', text, v.style, v.vvm, m.voice.style, m.voice.vvm, m.rate, pr.speed, pr.pitch, pr.intonation, pr.volume, pr.pause]);
    final hit = disk?.read(key);
    if (hit != null) return VvResult(hit.wav, hit.moras);
    final r = await VoicevoxDevice.instance.ttsMix(text, v.style, v.vvm, m.voice.style, m.voice.vvm, m.rate, pr);
    unawaited(disk?.write(key, CachedAudio(r.wav, r.moras)));
    return r;
  }

  /// Device synthesis with a disk cache (temp dir «vv/»): the same sentence in the same voice plays instantly
  /// the second time.
  Future<VvResult> _cachedTts(String text, int style, String vvm, VvProsody pr) async {
    final disk = await _diskCache();
    final key = audioKey([text, style, vvm, pr.speed, pr.pitch, pr.intonation, pr.volume, pr.pause]);
    final hit = disk?.read(key);
    if (hit != null) return VvResult(hit.wav, hit.moras);
    final r = await (engineTtsOverride ?? VoicevoxDevice.instance.tts)(text, style, vvm, pr);
    unawaited(disk?.write(key, CachedAudio(r.wav, r.moras)));
    return r;
  }

  static double _agePitch(String age) => switch (age) { 'child' => 0.08, 'elem' => 0.05, 'teen' => 0.02, 'adult' => -0.02, 'elder' => -0.05, _ => 0.0 };

  VoiceSlot? _nearestInstalled(VoiceSlot s, Set<String> installed) {
    final same = catalog.slots.where((x) => x.gender == s.gender && installed.contains(x.emotion('neutral').vvm)).toList();
    if (same.isNotEmpty) return same.first;
    final any = catalog.slots.where((x) => installed.contains(x.emotion('neutral').vvm)).toList();
    return any.isEmpty ? null : any.first;
  }

  Future<Uint8List> _gemini(String text, VoiceSlot slot, String emotion, String model, String lang) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'tts'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final key = sha1.convert(utf8.encode([text, slot.geminiVoice, emotion, model, lang].join('|'))).toString();
    final f = File(p.join(dir.path, '$key.wav'));
    final mem = memCache.get('gemini:$key');
    if (mem != null) return mem.wav;
    if (f.existsSync()) return f.readAsBytes();
    final j = await api!.tts({'text': text, 'voice': slot.geminiVoice ?? 'ja-jp-assistant-4', 'style': _geminiStyle[emotion] ?? '', 'model': model, 'lang': lang});
    final bytes = base64Decode(j['audio_b64'] as String);
    // a provider that silently left words out is not cached, and the caller falls back to a full engine
    if (looksTruncated(text, decodeWavDurationMs(bytes))) throw StateError('صدای آنلاین بخشی از متن را نخواند');
    memCache.put('gemini:$key', CachedAudio(bytes, const []));
    unawaited(f.writeAsBytes(bytes).then((_) {}, onError: (_) {}));
    return bytes;
  }

  Future<Uint8List> _neural(String text, String voice, double rate) async {
    final key = audioKey(['edge', voice, rate, text]);
    final mem = memCache.get(key);
    if (mem != null) return mem.wav;
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'edge'));
    final f = File(p.join(dir.path, '$key.mp3'));
    if (f.existsSync()) return f.readAsBytes();
    final j = await (api! as NeuralVoiceApi).ttsNeural({'text': text, 'voice': voice, 'rate': ((rate - 1) * 100).round()});
    final bytes = base64Decode(j['audio_b64'] as String);
    // MP3 at 48 kbit/s: a reply far too short for the text means words were dropped → fall back, never cache it
    if (looksTruncated(text, bytes.length * 8 ~/ 48)) throw StateError('صدای آنلاین بخشی از متن را نخواند');
    memCache.put(key, CachedAudio(bytes, const []));
    unawaited(() async {
      try {
        if (!dir.existsSync()) dir.createSync(recursive: true);
        await f.writeAsBytes(bytes);
      } catch (_) {}
    }());
    return bytes;
  }

  Future<void> _playMp3(int gen, SpeakRequest r, Uint8List mp3, String engine) async {
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_play_${gen % 4}.mp3'));
    await f.writeAsBytes(mp3);
    if (gen != _gen) return;
    state.value = Playback(key: r.key, loading: true, durMs: mp3.length * 8 ~/ 48, engine: engine);
    await _listen(gen, r);
    await player.setPlaybackRate(1.0);
    _markFirstSound(engine);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  Future<void> _playAsset(int gen, SpeakRequest r, ClipInfo c, double rate, String engine, {bool fallback = false}) async {
    state.value = Playback(key: r.key, loading: true, moras: c.moras, durMs: c.ms, engine: engine, fallback: fallback);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    _markFirstSound(engine);
    await player.play(AssetSource(c.asset));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  Future<void> _playWav(int gen, SpeakRequest r, Uint8List wav, List<(String, int, int)> moras0, VoiceSelection sel, VoiceSlot? slot, String engine, {required bool fallback, bool applyFx = false, double rate = 1.0}) async {
    var bytes = wav;
    var moras = moras0;
    final chain = _fxChain(sel, slot);
    if (applyFx && chain.isNotEmpty) {
      bytes = await compute(_applyChain, (bytes, chain));
      // giant / tiny / glitch change the speech length: keep the karaoke highlight on the word being heard
      moras = scaleMoras(moras, effectTimeScale(chain));
    }
    if (gen != _gen) return;
    await _playFinal(gen, r, CachedAudio(bytes, moras), engine, fallback: fallback, rate: rate);
  }

  /// Plays audio whose effects are already applied (from the memory cache or just made).
  Future<void> _playFinal(int gen, SpeakRequest r, CachedAudio a, String engine, {required bool fallback, double rate = 1.0}) async {
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_play_${gen % 4}.wav'));
    await f.writeAsBytes(a.wav);
    if (gen != _gen) return;
    state.value = Playback(key: r.key, loading: true, moras: a.moras, durMs: decodeWavDurationMs(a.wav), engine: engine, fallback: fallback);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    _markFirstSound(engine);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  void _markFirstSound(String engine) {
    final sw = _ttfs;
    if (sw == null || lastTtfsMs != null) return;
    lastTtfsMs = sw.elapsedMilliseconds;
    debugPrint('[voice] first sound after $lastTtfsMs ms ($engine)');
  }

  Future<void> _listen(int gen, SpeakRequest r) async {
    await _posSub?.cancel();
    await _doneSub?.cancel();
    _posSub = player.onPositionChanged.listen((d) {
      if (gen == _gen) state.value = state.value.copyWith(posMs: d.inMilliseconds, playing: true, loading: false);
    });
    _doneSub = player.onPlayerComplete.listen((_) {
      if (gen != _gen) return;
      state.value = state.value.copyWith(playing: false, posMs: state.value.durMs);
      if (prefs.loop) {
        Future.delayed(const Duration(milliseconds: 450), () {
          if (gen == _gen) speak(r);
        });
      }
    });
  }

  Future<void> _phone(int gen, SpeakRequest r, double rate, {required bool fallback}) async {
    final t = _tts ??= FlutterTts();
    await t.setLanguage(r.lang == 'en' ? 'en-US' : 'ja-JP');
    await t.setSpeechRate(0.5 * rate);
    await t.awaitSpeakCompletion(false);
    t.setProgressHandler((text, start, end, word) {
      if (gen == _gen) state.value = state.value.copyWith(charPos: start, playing: true, loading: false);
    });
    t.setCompletionHandler(() {
      if (gen != _gen) return;
      state.value = state.value.copyWith(playing: false, charPos: -1);
      if (prefs.loop) {
        Future.delayed(const Duration(milliseconds: 450), () {
          if (gen == _gen) speak(r);
        });
      }
    });
    state.value = Playback(key: r.key, loading: false, playing: true, engine: 'phone', fallback: fallback);
    _markFirstSound('phone');
    final res = await t.speak(r.text);
    if (res != 1 && res != null && res != true) throw StateError('TTS گوشی پاسخ نداد');
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _doneSub?.cancel();
    _player?.dispose();
    super.dispose();
  }
}

/// One synthesised piece of a long text.
class _Piece {
  _Piece(this.bytes, this.moras, this.engine, {this.mp3 = false, this.rate = 1.0});
  final Uint8List bytes;
  final List<(String, int, int)> moras;
  final String engine;
  final bool mp3;
  final double rate;
}

/// Splits [text] for speaking at 。！？、 (and ASCII ! ? , .), and newlines; each piece keeps its punctuation, and
/// the pieces join back to exactly [text] (nothing is dropped or changed). Pieces shorter than [minChars] are
/// joined to the next one, so a lone 「はい、」 does not become its own synthesis call.
List<String> splitSpeechChunks(String text, {int minChars = 4}) {
  final raw = <String>[];
  final buf = StringBuffer();
  final rs = text.runes.toList();
  for (var i = 0; i < rs.length; i++) {
    final c = String.fromCharCode(rs[i]);
    buf.write(c);
    final isBreak = '。！？、!?\n'.contains(c);
    if (!isBreak) continue;
    // keep closing quotes / repeated marks / spaces with this piece
    while (i + 1 < rs.length && '」』）)！？!?。…\n 　'.contains(String.fromCharCode(rs[i + 1]))) {
      buf.write(String.fromCharCode(rs[++i]));
    }
    raw.add(buf.toString());
    buf.clear();
  }
  if (buf.isNotEmpty) raw.add(buf.toString());
  final out = <String>[];
  var carry = '';
  bool speakable(String s) => RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF\uFF66-\uFF9Fa-zA-Z0-9０-９]').hasMatch(s);
  for (final piece in raw) {
    final t = carry + piece;
    final letters = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFFa-zA-Z0-9０-９]').allMatches(t).length;
    if (letters < minChars || !speakable(t)) {
      carry = t;
      continue;
    }
    out.add(t);
    carry = '';
  }
  if (carry.isNotEmpty) {
    if (out.isEmpty) {
      out.add(carry);
    } else if (!speakable(carry)) {
      out[out.length - 1] += carry; // trailing punctuation / spaces stay with the last piece
    } else {
      out.add(carry);
    }
  }
  return out;
}

Uint8List _applyChain((Uint8List, List<String>) a) {
  final pcm = decodeWav(a.$1);
  var x = pcm.samples;
  for (final id in a.$2) {
    x = id.startsWith('emotion:') ? emotionFx(id.substring(8), x, pcm.sampleRate) : (effectById(id)?.run(x, pcm.sampleRate) ?? x);
  }
  return encodeWav(Pcm(x, pcm.sampleRate));
}

/// True when an online voice clearly left part of [text] out (a provider that silently drops words): less than
/// 45 ms of audio per kana/kanji. Then the next engine (on-device / phone) speaks the full text.
bool looksTruncated(String text, int durMs) {
  final n = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').allMatches(text).length;
  if (n < 4 || durMs <= 0) return false;
  return durMs < n * 45;
}

int decodeWavDurationMs(Uint8List wav) {
  try {
    final pcm = decodeWav(wav);
    return (pcm.seconds * 1000).round();
  } catch (_) {
    return 0;
  }
}
