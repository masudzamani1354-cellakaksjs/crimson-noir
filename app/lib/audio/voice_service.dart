// One place that speaks Japanese (and English): bundled clips → on-device VOICEVOX → Gemini TTS → phone TTS,
// with repeat, loop, slow mode, effects, karaoke timing and the «صدای جایگزین» fallback flag.
// Persian is NEVER spoken: requests containing Persian/Arabic script are refused here.
import 'dart:async';
import 'dart:math' as math;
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
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/api_client.dart';
import '../core/api/api_errors.dart';
import '../core/device_tier.dart';
import '../core/memory_guard.dart';
import '../core/off_main.dart';
import '../core/platform/desktop.dart';
import 'audio_cache.dart';
import '../features/readings/mecari/mecari_device.dart' show Mecari;
import '../features/readings/mecari/mecari_models.dart';
import 'fa/fa_speech.dart';
import 'fa/fa_text.dart';
import 'karaoke.dart' show KaraokeSync, pieceCharAt;
import 'fa/fa_voices.dart';
import 'fa/piper_device.dart';
import 'dsp/effects.dart';
import 'irodori_pack.dart';
import 'dsp/ogg_opus.dart';
import 'dsp/wav.dart';
import 'engines/voicevox_device.dart';
import 'engines/voicevox_ffi.dart';
import 'engines/world_morph.dart';
import 'reading_guard.dart';
import 'voice_catalog.dart';
import 'voice_descriptions.dart';
import 'voice_models.dart';
import 'voice_policy.dart';
import 'voice_prefs.dart';
import '../core/mode/app_side.dart';

part 'fa/fa_speak_part.dart';

/// The chosen voice/style's model is not on the phone. Never answered by a silent substitute voice: the
/// message (Persian) is shown and nothing else plays.
class VoiceModelMissing implements Exception {
  VoiceModelMissing(this.message);
  final String message;
  @override
  String toString() => message;
}

final RegExp _persian = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
final RegExp _japanese = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF\uFF66-\uFF9F]');

/// A reference recording made on the device for the pronunciation lab: WAV bytes and, for VOICEVOX, the real
/// per-mora timings (kana, start ms, end ms).
class ReferenceAudio {
  const ReferenceAudio(this.wav, this.moras, this.engine);
  final Uint8List wav;
  final List<(String, int, int)> moras;
  final String engine;
}

class ReferenceUnavailable implements Exception {
  ReferenceUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

/// VOICEVOX style names that are a speaker's plain, neutral voice.
bool isNeutralStyleName(String n) => const {'ノーマル', 'ふつう', '普通', 'normal', 'Normal', 'ニュートラル'}.contains(n.trim());

class SpeakRequest {
  SpeakRequest(this.text, {this.lang = 'ja', this.clipId, this.voice, String? key, this.clipSlotSuffix = false, this.pack, this.character = false, this.neural, this.fa, this.freeOnly = false, this.rate})
      : key = key ?? text;

  /// Playback speed for this item only (e.g. 0.75 for the slow replay in the pronunciation lab); null = the
  /// user's «آهسته» setting. Synthesis speed (and every cache key) follows it.
  final double? rate;

  /// Only free, unlimited engines (Edge / on-device VOICEVOX / bundled clips / the phone's voice): the automatic
  /// Gemini TTS fallback is skipped. Gemini speaks only when the user picked a Gemini engine for that voice.
  final bool freeOnly;

  /// Persian (lang 'fa'): speak with exactly this engine/voice/emotion (picker preview) instead of the saved choice.
  final FaSpec? fa;

  /// Speak with exactly this online neural voice (picker preview), whatever the app-wide choice is.
  final String? neural;

  /// Speak with exactly this downloaded on-device voice (picker preview), whatever the app-wide choice is.
  final PackVoice? pack;

  /// A story character's own voice (dialogues) or a catalog-voice preview: the app-wide on-device voice
  /// ([VoicePrefs.packVoice]) does not replace it.
  final bool character;

  /// Japanese (or English) text; Persian only with lang 'fa' (fa/fa_speak_part.dart).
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
  const Playback({this.key, this.playing = false, this.loading = false, this.posMs = 0, this.durMs = 0, this.moras = const [], this.charPos = -1, this.charEnd = -1, this.engine = '', this.fallback = false, this.error, this.notice});
  final String? key;
  final bool playing;
  final bool loading;
  final int posMs;
  final int durMs;
  final List<(String, int, int)> moras;

  /// Phone TTS progress (character offset), -1 when unknown. Persian: start of the word being heard in the
  /// ORIGINAL text of the request (fa/fa_speech.dart maps the voice's text back to it).
  final int charPos;

  /// Persian: end of that word in the original text (a word typed as two, «می خواهم», is one spoken word); -1 = none.
  final int charEnd;
  final String engine;
  final bool fallback;
  final String? error;

  /// Why the chosen engine did not speak this item (e.g. no Irodori clip for free text); shown in Persian
  /// alongside the «جایگزین» label, so a stand-in voice is never silent about it.
  final String? notice;

  Playback copyWith({bool? playing, bool? loading, int? posMs, int? durMs, List<(String, int, int)>? moras, int? charPos, int? charEnd, String? engine, bool? fallback, String? error}) => Playback(
    key: key,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    posMs: posMs ?? this.posMs,
    durMs: durMs ?? this.durMs,
    moras: moras ?? this.moras,
    charPos: charPos ?? this.charPos,
    charEnd: charEnd ?? this.charEnd,
    engine: engine ?? this.engine,
    fallback: fallback ?? this.fallback,
    error: error,
    notice: notice,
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
  Future<void>? _loading;

  /// Loads the clip indexes once; concurrent callers share the same load (audit 2026-12-27: several screens asked at
  /// start-up and each decoded every index again), and the JSON is decoded off the UI thread.
  Future<void> load([AssetBundle? bundle]) {
    if (_loaded) return Future.value();
    return _loading ??= _load(bundle ?? rootBundle).whenComplete(() => _loading = null);
  }

  Future<void> _load(AssetBundle b) async {
    final raws = <String>[];
    for (final name in const ['kana', 'phrasebook', 'dialogues', 'grammar', 'preview']) {
      try {
        raws.add(await b.loadString('assets/audio/index_$name.json', cache: false));
      } catch (_) {
        /* an index may be missing in a partial build */
      }
    }
    final parsed = await _parseClipIndexesInBackground(raws);
    _m.addAll(parsed);
    _loaded = true;
  }

  ClipInfo? operator [](String id) => _m[id];
  int get length => _m.length;
}

Future<Map<String, ClipInfo>> _parseClipIndexesInBackground(List<String> raws) =>
    OffMain.run(() => _parseClipIndexes(raws), debugName: 'cn-clips');

Map<String, ClipInfo> _parseClipIndexes(List<String> raws) {
  final out = <String, ClipInfo>{};
  for (final raw in raws) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in j.entries) {
        final v = (e.value as Map).cast<String, dynamic>();
        out[e.key] = ClipInfo(
          'audio/${v['file']}',
          [for (final m in v['moras'] as List) ((m as List)[0] as String, (m[1] as num).toInt(), (m[2] as num).toInt())],
          (v['ms'] as num?)?.toInt() ?? 0,
          v['slot'] as String? ?? '',
          v['emotion'] as String? ?? 'neutral',
          v['effect'] as String?,
        );
      }
    } catch (_) {
      /* a malformed index is skipped */
    }
  }
  return out;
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

  /// > 0 while a screen that must never fall back to Gemini TTS is open («مکالمه»): every [speak] then behaves as
  /// [SpeakRequest.freeOnly], including the karaoke / variants play buttons inside it.
  static int freeOnlyScope = 0;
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
  /// Sized by the device tier (half on 2–3 GB phones); dropped entirely under memory pressure (MemoryGuard).
  final AudioLru memCache = AudioLru(maxEntries: DeviceTier.I.scaled(96), maxBytes: DeviceTier.I.scaled(24 << 20, min: 4 << 20));
  DiskAudioCache? _disk;

  /// Time to first sound of the last play (speak() → player start), for logs and tests.
  int? lastTtfsMs;
  Stopwatch? _ttfs;

  /// Max wait for an online voice before falling back to the next engine (the user's target: first sound within
  /// about 1 s for a word and at most 5 s for a sentence, so an online voice gets 4 s, then the phone's engines).
  Duration onlineTimeout = const Duration(seconds: 4);

  SpeakRequest? _last;
  int _gen = 0;
  String? _notice;

  /// Irodori-TTS clip pack (downloaded; see irodori_pack.dart).
  IrodoriStore irodori = IrodoriStore.instance;
  bool? _deviceShipped;
  int _prefetchGen = 0;

  static Future<VoiceService> init({VoiceApi? api}) async {
    final s = VoiceService(prefs: await VoicePrefs.load(), catalog: await VoiceCatalog.load(), api: api);
    await s.clips.load();
    await VoiceDescriptions.load();
    try {
      KaraokeSync.offsetMs = (await SharedPreferences.getInstance()).getInt('karaoke.offset_ms') ?? 0;
    } catch (_) {}
    _instance = s;
    // keep the chosen on-device voice warm: load the engine + model now and whenever the voice changes
    s.prefs.addListener(s._onPrefs);
    // low tier: the model loads on the first play instead of at start-up (keeps start-up and RAM light)
    if (DeviceTier.I.warmUpVoiceAtStart) unawaited(s.warmUp());
    MemoryGuard.I.register('voice-audio', s.memCache.clear);
    return s;
  }

  String? _warmed;

  /// The model + style that the next play will use: the app-wide downloaded voice, else the regular voice
  /// (the selected slot with its real style for the selected emotion).
  (String, int)? warmTarget() {
    final pack = prefs.packVoice;
    if (pack != null) return (pack.vvm, pack.style);
    if (catalog.slots.isEmpty) return null;
    final sel = prefs.selection;
    final slot = catalog.slot(sel.slot);
    if (prefs.engineFor(slot.id) != VoiceEngine.auto && prefs.engineFor(slot.id) != VoiceEngine.voicevox) return null;
    final e = realStyleFor(slot, sel.emotion);
    return (e.vvm, e.style);
  }

  void _onPrefs() {
    final t = warmTarget();
    if (t != null && '${t.$1}#${t.$2}' != _warmed) unawaited(warmUp());
  }

  /// Starts the on-device engine and loads the voice that will speak next (a downloaded voice or a regular
  /// one) in its background isolate, with one tiny synthesis so the first tap does not pay ONNX Runtime's
  /// first-run cost. No-op without the engine or the model. Never throws.
  Future<void> warmUp() async {
    final t = warmTarget();
    if (t == null || !prefs.onDevice) return;
    _warmed = '${t.$1}#${t.$2}';
    try {
      _deviceShipped ??= await VoicevoxDevice.instance.shipped();
      if (_deviceShipped != true) return;
      if (!(await VoicevoxDevice.instance.installedModels()).contains(t.$1)) return;
      final sw = Stopwatch()..start();
      await (preloadOverride ?? (String vvm, int style) => VoicevoxDevice.instance.preload(vvm, style: style))(t.$1, t.$2);
      debugPrint('[voice] warm-up ${t.$1} style ${t.$2}: ${sw.elapsedMilliseconds} ms');
    } catch (e) {
      debugPrint('[voice] warm-up failed: $e');
    }
  }

  bool _engineWarm(String vvm) => engineWarmOverride?.call(vvm) ?? VoicevoxDevice.instance.modelWarm(vvm);

  /// Test seam for [warmUp]'s engine call.
  @visibleForTesting
  Future<void> Function(String vvm, int style)? preloadOverride;

  Future<DiskAudioCache?> _diskCache() async {
    if (_disk != null) return _disk;
    try {
      return _disk = DiskAudioCache(Directory(p.join((await getTemporaryDirectory()).path, 'vv')));
    } catch (_) {
      return null;
    }
  }

  /// The slot's own character DSP (part of that voice, e.g. the aged voice) and the effect the user picked.
  /// No simulated emotion (tremble/breath/wobble): a style is only ever the speaker's real VOICEVOX style.
  List<String> _fxChain(VoiceSelection sel, VoiceSlot? slot) => [
    if (slot?.dsp != null) 'emotion:${slot!.dsp}',
    if (sel.effect != 'none') sel.effect,
  ];

  String _packKey(String text, PackVoice v, VoiceSelection sel, double rate) {
    final m = v == prefs.packVoice ? prefs.packMix : null;
    return audioKey(['voicevox', 'pack', v.vvm, v.style, text, sel.emotion, sel.effect, rate, if (prefs.pitch != 0) 'pitch:${prefs.pitch}', ..._fxChain(sel, null), if (m != null) 'mix:${m.voice.id}@${m.rate}']);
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
    // the downloaded voice IS a real style (pack.style); no emotion preset is layered on it
    const emo = 'neutral';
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
    final rate = prefs.rate;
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
    _paused = false;
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _tts?.stop();
    } catch (_) {}
    state.value = Playback(key: state.value.key, engine: state.value.engine, fallback: state.value.fallback);
  }

  /// Paused by the user (mini-player, notification, headset button): [resume] continues where it stopped.
  bool get paused => _paused;
  bool _paused = false;

  Future<void> pause() async {
    if (!(state.value.playing)) return;
    try {
      await _player?.pause();
    } catch (_) {}
    try {
      await _tts?.pause();
    } catch (_) {}
    _paused = true;
    state.value = state.value.copyWith(playing: false);
  }

  Future<void> resume() async {
    if (!_paused) return;
    _paused = false;
    try {
      await _player?.resume();
      state.value = state.value.copyWith(playing: true);
    } catch (_) {
      await repeat();
    }
  }

  /// The last thing spoken (the mini-player's title and «next sentence»).
  SpeakRequest? get lastRequest => _last;

  Future<void> repeat() async {
    final l = _last;
    if (l != null) await speak(l);
  }

  /// Makes [r]'s audio in the background WITHOUT playing it, so a [speak] of the same request that follows starts at
  /// once (the next sentence of an AI answer while the current one plays, the next dialogue line). Same engine
  /// choice and cache key as [speak]; shares an in-flight request with it. Persian: the first pieces with the
  /// chosen free voice (never Gemini, whose quota is tiny). Japanese: the downloaded on-device voice or the
  /// online neural voice when that is what [speak] would use. Never throws; a no-op when nothing can be made ahead.
  Future<void> prefetchRequest(SpeakRequest r) async {
    try {
      if (r.lang == 'fa' || (_persian.hasMatch(r.text) && !_japanese.hasMatch(r.text))) {
        await _faPrefetch(r.lang == 'fa' ? r : asPersian(r));
        return;
      }
      if (_persian.hasMatch(r.text) || r.text.trim().isEmpty) return;
      final rate = r.rate ?? prefs.rate;
      final neural = r.neural ?? (r.character || r.pack != null ? null : prefs.neuralVoice);
      if (neural != null && api is NeuralVoiceApi) {
        await _neural(r.text, neural, rate).timeout(onlineTimeout);
        return;
      }
      final pack = r.pack ?? (r.character ? null : prefs.packVoice);
      if (pack != null && (r.pack != null || prefs.onDevice)) {
        final sel = r.voice ?? prefs.selection;
        final key = _packKey(r.text, pack, sel, rate);
        if (memCache.contains(key)) return;
        final res = await _packSynth(r.text, pack, sel.emotion, rate);
        await _finalAudio(key, res.wav, res.moras, sel, null);
      }
    } catch (_) {
      /* best effort */
    }
  }

  /// [r] as a Persian request (same key, speed and voice choice).
  SpeakRequest asPersian(SpeakRequest r) => SpeakRequest(r.text, lang: 'fa', key: r.key, rate: r.rate, fa: r.fa, freeOnly: r.freeOnly);

  /// Toggle: tapping the playing item stops it.
  Future<void> toggle(SpeakRequest r) async {
    if (isPlaying(r.key)) return stop();
    return speak(r);
  }

  Future<void> speak(SpeakRequest r) async {
    if (r.lang == 'fa') return _speakFa(r);
    if (_persian.hasMatch(r.text)) {
      // Persian text sent without lang 'fa' (a generic play button): read by the Persian voice (Iranian Edge voice /
      // offline Piper), never by a Japanese engine. Mixed Persian + Japanese in one item stays refused: each
      // language has its own engine, one engine per utterance.
      if (!_japanese.hasMatch(r.text)) return _speakFa(asPersian(r));
      state.value = Playback(key: r.key, error: tr('این متن فارسی و ژاپنی را با هم دارد؛ هر زبان را جدا پخش کنید.', 'ペルシア語と日本語がまざっています。言葉ごとに分けて再生してください。'));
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
    final rate = r.rate ?? prefs.rate;
    var engine = prefs.engineFor(slot.id);
    final errors = <String>[];
    _notice = null;

    // Irodori-TTS: pre-generated clips of the FIXED lines (the model cannot run on the phone). Chosen per voice
    // (engine «Irodori») or app-wide for the dialogues. The whole item is the Irodori clip, or — when there is none
    // (free text, a line left out of the pack, pack not installed) — the whole item goes to the regular chain with
    // a Persian notice and the «جایگزین» label; never a switch half-way through.
    final irodoriWanted = r.lang == 'ja' && (engine == VoiceEngine.irodori || (prefs.irodoriDialogues && (r.clipId ?? '').startsWith('dl.')));
    if (irodoriWanted) {
      final lib = await irodori.clips();
      if (gen != _gen) return;
      final ic = r.clipId == null ? null : lib[r.clipId!];
      if (ic != null) {
        unawaited(prefs.count('irodori'));
        await _playIrodori(gen, r, ic, rate);
        return;
      }
      _notice = lib.isEmpty
          ? tr('بسته‌ی Irodori نصب نیست («تنظیمات ← بسته‌های دانلودی»)؛ این جمله با موتور همیشگی خوانده شد.', 'Irodori のパックが入っていません（「設定 → ダウンロード」）。この文はいつものエンジンで読みました。')
          : r.clipId == null
              ? trp('Irodori فقط جمله‌های آماده‌ی گفت‌وگوها را دارد (متن آزاد روی گوشی ساخته نمی‌شود)؛ این جمله با موتور همیشگی خوانده شد.', 'Irodori にあるのは用意された会話の文だけです（自由な文は端末《たんまつ》では作れません）。この文はいつものエンジンで読みました。')
              : tr('برای این جمله کلیپ Irodori نیست (در بررسی کیفیت کنار گذاشته شده یا جزو گفت‌وگوها نیست)؛ با موتور همیشگی خوانده شد.', 'この文には Irodori の音声がありません（品質チェックで外したか、会話に入っていない文です）。いつものエンジンで読みました。');
      if (engine == VoiceEngine.irodori) engine = VoiceEngine.auto;
    }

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
      } on VoiceModelMissing catch (e) {
        state.value = Playback(key: r.key, error: e.message);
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
      } on VoiceModelMissing catch (e) {
        state.value = Playback(key: r.key, error: e.message);
        return;
      } catch (e) {
        errors.add('VOICEVOX: $e');
      }
    }
    // auto: the lighter Gemini voice (≈100 texts/day free) before falling back to the phone's voice
    final gm = geminiTtsModelFor(engine, freeOnly: r.freeOnly || freeOnlyScope > 0);
    if (gm != null && api != null) {
      try {
        final wav = await _gemini(r.text, slot, sel.emotion, gm, r.lang).timeout(onlineTimeout);
        if (gen != _gen) return;
        // Gemini standing in for the on-device voice (auto) is marked «صدای جایگزین»
        await _playWav(gen, r, wav, const [], sel, slot, 'gemini', fallback: engine.geminiModel == null, applyFx: true, rate: rate);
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
    state.value = Playback(key: r.key, error: errors.isEmpty ? tr('هیچ صدایی در دسترس نیست (صدای جایگزین خاموش است).', '使える声がありません（代わりの声はオフです）。') : tr('پخش نشد: ${errors.join(' · ')}', '再生できませんでした：${errors.join('・')}'));
  }

  /// One piece of a long text. With [only] null, made by the first engine that answers, in the same order as
  /// [speak]: online neural (timeout) → the app-wide downloaded voice → the slot's on-device voice → Gemini
  /// (timeout). With [only] set (the engine the first piece used), ONLY that engine is tried, so one utterance
  /// never changes voice half-way.
  Future<_Piece> _synthPiece(String text, SpeakRequest r, VoiceSelection sel, VoiceSlot slot, double rate, VoiceEngine engine, {String? only}) async {
    final errors = <String>[];
    bool may(String src) => only == null || only == src;
    final neural = r.neural ?? (r.character || r.pack != null ? null : prefs.neuralVoice);
    if (may('edge') && neural != null && api is NeuralVoiceApi) {
      try {
        return _Piece(await _neural(text, neural, rate).timeout(onlineTimeout), const [], 'edge', mp3: true, src: 'edge');
      } catch (e) {
        errors.add('Edge: $e');
      }
    }
    final pack = r.pack ?? (r.character ? null : prefs.packVoice);
    if (may('pack') && pack != null && (r.pack != null || prefs.onDevice)) {
      try {
        final key = _packKey(text, pack, sel, rate);
        final hit = memCache.get(key);
        if (hit != null) return _Piece(hit.wav, hit.moras, 'voicevox', src: 'pack');
        final res = await _packSynth(text, pack, sel.emotion, rate);
        final a = await _finalAudio(key, res.wav, res.moras, sel, null);
        return _Piece(a.wav, a.moras, 'voicevox', src: 'pack');
      } on VoiceModelMissing {
        rethrow;
      } catch (e) {
        errors.add('VOICEVOX (${pack.speaker}): $e');
      }
    }
    if (may('vv') && (engine == VoiceEngine.auto || engine == VoiceEngine.voicevox) && prefs.onDevice) {
      try {
        final res = await (deviceSynthOverride ?? _vvDevice)(text, slot, sel.emotion, rate);
        final chain = _fxChain(sel, slot);
        var bytes = res.wav;
        var moras = res.moras;
        if (chain.isNotEmpty) {
          bytes = await compute(_applyChain, (bytes, chain));
          moras = scaleMoras(moras, effectTimeScale(chain));
        }
        return _Piece(bytes, moras, 'voicevox', src: 'vv');
      } on VoiceModelMissing {
        rethrow;
      } catch (e) {
        errors.add('VOICEVOX: $e');
      }
    }
    final gm = geminiTtsModelFor(engine, freeOnly: r.freeOnly || freeOnlyScope > 0);
    if (may('gemini') && gm != null && api != null) {
      try {
        final wav = await _gemini(text, slot, sel.emotion, gm, r.lang).timeout(onlineTimeout);
        final chain = _fxChain(sel, slot);
        return _Piece(chain.isEmpty ? wav : await compute(_applyChain, (wav, chain)), const [], 'gemini', rate: rate, src: 'gemini', fallback: engine.geminiModel == null);
      } catch (e) {
        errors.add('Gemini: $e');
      }
    }
    throw StateError(errors.isEmpty ? 'no engine' : errors.join(' · '));
  }

  /// Plays [chunks] one after another, making piece n+1 while piece n plays. Every piece after the first is made
  /// by the first piece's engine (one retry; never a hand-off to another engine or the phone's voice). Returns
  /// false when not even the first piece could be made (the caller then tries the whole text).
  Future<bool> _speakChunked(int gen, SpeakRequest r, List<String> chunks, VoiceSelection sel, VoiceSlot slot, double rate, VoiceEngine engine) async {
    _Piece first;
    try {
      first = await _synthPiece(chunks[0], r, sel, slot, rate, engine);
    } on VoiceModelMissing catch (e) {
      state.value = Playback(key: r.key, error: e.message);
      return true;
    } catch (_) {
      return false;
    }
    if (gen != _gen) return true;
    // the logs describe the LAST chunked play only (a 7-hour session used to keep every piece it ever played)
    chunkLog.clear();
    engineLog.clear();
    final lock = first.src;
    Future<_Piece> make(int i) => _synthPiece(chunks[i], r, sel, slot, rate, engine, only: lock);
    final starts = <int>[0];
    for (final c in chunks) {
      starts.add(starts.last + c.length);
    }
    // every later piece is made AHEAD (Edge: 3 at once; the on-device engine and Gemini one at a time), and the
    // pieces already made when one ends are joined into ONE sound: no player restart (= no audible gap) at every
    // 、 or 。 of a long text
    final jobs = List<_FaJob?>.filled(chunks.length, null);
    jobs[0] = _FaJob(Future.value(first));
    final maxPar = lock == 'edge' ? 3 : 1;
    var nextIdx = 1, running = 0;
    void pump() {
      while (gen == _gen && running < maxPar && nextIdx < chunks.length) {
        final i = nextIdx++;
        running++;
        jobs[i] = _FaJob(make(i).whenComplete(() {
          running--;
          pump();
        }));
      }
    }

    pump();
    var i = 0;
    while (i < chunks.length) {
      if (gen != _gen) return true;
      await jobs[i]!.done;
      if (gen != _gen) return true;
      var piece = jobs[i]!.piece;
      if (piece == null) {
        try {
          piece = await make(i); // one retry, same engine
        } catch (e) {
          if (gen != _gen) return true;
          state.value = Playback(key: r.key, engine: first.engine, error: tr('پخش از «${chunks[i]}» به بعد با ${_engineFa(first.engine)} ممکن نشد: $e', '「${chunks[i]}」から先は ${_engineFa(first.engine)} で再生できませんでした：$e'));
          return true;
        }
        if (gen != _gen) return true;
      }
      final group = <_Piece>[piece];
      var j = i + 1;
      while (j < chunks.length && jobs[j]?.piece != null) {
        group.add(jobs[j]!.piece!);
        j++;
      }
      for (var k = i; k < j; k++) {
        chunkLog.add(chunks[k]);
        engineLog.add(group[k - i].src);
      }
      final a = group.length == 1 ? group.single : joinPieces(group, [for (var k = i; k < j; k++) chunks[k].length]);
      await _playPiece(gen, r, a, starts[i], starts[j] - starts[i], i);
      if (gen != _gen) return true;
      i = j;
    }
    if (gen == _gen && prefs.loop) {
      Future.delayed(const Duration(milliseconds: 450), () {
        if (gen == _gen) speak(r);
      });
    }
    return true;
  }

  static String _engineFa(String e) => switch (e) { 'voicevox' => 'VOICEVOX', 'edge' => 'Edge', 'gemini' => 'Gemini', 'piper' => 'Piper', _ => e };

  /// Engine of each piece of the last chunked play (tests: one utterance = one engine).
  @visibleForTesting
  final List<String> engineLog = [];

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
    state.value = Playback(key: r.key, loading: index == 0, playing: index > 0, durMs: durMs, charPos: charStart, engine: a.engine, fallback: a.fallback || _notice != null, notice: _notice);
    await _posSub?.cancel();
    await _doneSub?.cancel();
    final finished = Completer<void>();
    // the player's real position (audioplayers updates it every frame), corrected by the user's sync setting; the
    // word comes from the piece's mora timings when it has them, and speech silence at both ends is skipped
    final moras = a.moras; // media time, like the player's position (also when the player runs slower)
    final faWords = a.faWords;
    if (faWords.isNotEmpty) state.value = state.value.copyWith(charPos: -1, charEnd: -1);
    _posSub = player.onPositionChanged.listen((d) {
      if (gen != _gen) return;
      final pos = d.inMilliseconds + KaraokeSync.offsetMs;
      if (faWords.isNotEmpty) {
        // Persian: the word Edge said it was speaking (or the syllable estimate), in the original text
        var w = -1;
        for (var i = 0; i < faWords.length && faWords[i].$3 <= pos; i++) {
          w = i;
        }
        final hit = w < 0 ? null : faWords[w];
        state.value = state.value.copyWith(posMs: pos, playing: true, loading: false, charPos: hit?.$1 ?? -1, charEnd: hit?.$2 ?? -1);
        return;
      }
      if (a.segments.isNotEmpty) {
        // joined pieces: the piece being heard, with its own timings and characters
        var sg = a.segments.first;
        for (final x in a.segments) {
          if (x.$1 <= pos) sg = x;
        }
        final c = pieceCharAt(posMs: pos - sg.$1, durMs: sg.$4, charLen: sg.$3, moras: sg.$5);
        state.value = state.value.copyWith(posMs: pos, playing: true, loading: false, charPos: charStart + sg.$2 + math.max(0, c));
        return;
      }
      final c = pieceCharAt(posMs: pos, durMs: durMs, charLen: charLen, moras: moras);
      state.value = state.value.copyWith(posMs: pos, playing: true, loading: false, charPos: charStart + math.max(0, c));
    });
    _doneSub = player.onPlayerComplete.listen((_) {
      if (!finished.isCompleted) finished.complete();
    });
    await player.setPlaybackRate(a.rate);
    _markFirstSound(a.engine);
    await player.setVolume(prefs.volume);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
    // wait for the piece to end (or for a stop / a newer play)
    while (!finished.isCompleted && gen == _gen) {
      await Future.any([finished.future, Future<void>.delayed(const Duration(milliseconds: 100))]);
    }
    if (gen == _gen) state.value = state.value.copyWith(playing: false);
  }

  /// The slot's voice with the emotion's REAL VOICEVOX style (no pitch/speed/intonation imitation of an
  /// emotion: an emotion the speaker has no style for is spoken in its normal style). A missing model is
  /// reported in Persian ([VoiceModelMissing]); another voice never stands in.
  Future<VvResult> _vvDevice(String text, VoiceSlot slot, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError(trp('این نسخه موتور روی گوشی ندارد', 'このアプリには端末《たんまつ》のエンジンがありません'));
    final installed = await VoicevoxDevice.instance.installedModels();
    final n = slot.emotion('neutral');
    final e = realStyleFor(slot, emotion);
    if (!installed.contains(e.vvm)) {
      final styleFa = emotion == 'neutral' || e == n ? '' : tr(' (حالت «${catalog.emotionsFa[emotion] ?? emotion}»)', '（気持ち「${catalog.emotionsFa[emotion] ?? emotion}」）');
      throw VoiceModelMissing(trp('مدل صدای ${slot.speaker}$styleFa روی گوشی نیست؛ از «بسته‌های دانلودی» دانلودش کنید. صدای دیگری جایش پخش نمی‌شود.', '${slot.speaker}$styleFa の音声モデルが端末《たんまつ》にありません。「ダウンロード」から入れてください。代わりに別の声で流すことはしません。'));
    }
    // the character's own base prosody (the slot's voice design), the same for every style
    final prosody = VvProsody(speed: n.speed * rate, pitch: n.pitch, intonation: n.intonation, volume: n.volume, pause: n.pause);
    return _cachedTts(text, e.style, e.vvm, prosody);
  }

  /// On-device synthesis with a downloaded model's style; the emotion's prosody comes from the narrator slot (the
  /// catalog's full presets on a plain voice), its DSP is added in [_playWav].
  Future<VvResult> _vvPack(String text, PackVoice v, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError(trp('این نسخه موتور روی گوشی ندارد', 'このアプリには端末《たんまつ》のエンジンがありません'));
    final installed = await VoicevoxDevice.instance.installedModels();
    if (!installed.contains(v.vvm)) throw VoiceModelMissing(trp('مدل ${v.speaker} (${v.styleName}) روی گوشی نیست', '${v.speaker}（${v.styleName}）のモデルが端末《たんまつ》にありません'));
    return _cachedTts(text, v.style, v.vvm, VvProsody(speed: rate));
  }

  /// «ترکیب دو حالت»: both styles from one AudioQuery, morphed with WORLD on the phone (disk-cached like [_cachedTts]).
  Future<VvResult> _vvMix(String text, PackVoice v, PackMix m, String emotion, double rate) async {
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    if (_deviceShipped != true) throw StateError(trp('این نسخه موتور روی گوشی ندارد', 'このアプリには端末《たんまつ》のエンジンがありません'));
    final installed = await VoicevoxDevice.instance.installedModels();
    if (!installed.contains(v.vvm)) throw StateError(trp('مدل ${v.vvm} روی گوشی نیست', 'モデル ${v.vvm} が端末《たんまつ》にありません'));
    if (!installed.contains(m.voice.vvm)) throw StateError(trp('مدل ${m.voice.vvm} روی گوشی نیست', 'モデル ${m.voice.vvm} が端末《たんまつ》にありません'));
    final pr = VvProsody(speed: rate);
    final disk = await _diskCache();
    final plan = await readingPlan(text);
    final key = audioKey(['voicevox-world', 'mix', text, plan.kanaText, v.style, v.vvm, m.voice.style, m.voice.vvm, m.rate, pr.speed, pr.pitch, pr.intonation, pr.volume, pr.pause]);
    final hit = await disk?.read(key);
    if (hit != null) return VvResult(hit.wav, hit.moras);
    final r = await VoicevoxDevice.instance.ttsMix(text, v.style, v.vvm, m.voice.style, m.voice.vvm, m.rate, pr, kanaText: plan.kanaText, expected: plan.expected);
    unawaited(disk?.write(key, CachedAudio(r.wav, r.moras)));
    return r;
  }

  /// Test seam for the pronunciation lab: the reference recording (never a real engine in tests).
  @visibleForTesting
  Future<ReferenceAudio> Function(String text, String lang, double rate)? referenceOverride;

  /// The reference recording for the pronunciation lab, made ON THE DEVICE so it can be measured: Japanese with
  /// on-device VOICEVOX in a NEUTRAL style (the app-wide downloaded voice's neutral style when it has one, else the
  /// slot's neutral style), with its real per-mora timings; Persian with the offline Piper voice (no per-letter
  /// timings). Online voices (Edge / Gemini) come as compressed audio the app cannot measure, so they are never used
  /// here. Throws [ReferenceUnavailable] with a plain reason when no on-device voice is installed.
  Future<ReferenceAudio> referenceAudio(String text, String lang, {double rate = 1.0}) async {
    final o = referenceOverride;
    if (o != null) return o(text, lang, rate);
    if (lang == 'fa') {
      final fp = await FaVoicePrefs.load();
      final have = <String>{
        for (final v in kPiperFaVoices)
          if (await PiperDevice.instance.installed(v).catchError((_) => false)) v.id,
      };
      // the user's own pick, else Haaniye → Ganji; Amir only as the last installed voice (a measured reference)
      final use = autoPiperVoice(fp, have) ?? (have.contains('amir') ? piperVoiceById('amir') : null);
      if (use == null) {
        throw ReferenceUnavailable(trp('برای مقایسه‌ی دقیق، صدای آفلاین فارسی (Piper) لازم است: «تنظیمات ← صدا ← بسته‌های دانلودی». صداهای آنلاین را برنامه نمی‌تواند اندازه بگیرد.', '正確にくらべるには、ペルシア語のオフライン音声（Piper）が必要です：「設定 → 声 → ダウンロード」。オンラインの声はアプリで測《はか》れません。'));
      }
      final wav = await PiperDevice.instance.synth(prepareFaSpeech(text).spoken, use, speed: rate);
      return ReferenceAudio(wav, const [], 'piper');
    }
    _deviceShipped ??= await VoicevoxDevice.instance.shipped();
    final need = trp('برای مقایسه‌ی دقیق، صدای آفلاین ژاپنی (VOICEVOX) لازم است: «تنظیمات ← صدا ← بسته‌های دانلودی». صداهای آنلاین را برنامه نمی‌تواند اندازه بگیرد.', '正確にくらべるには、日本語のオフライン音声（VOICEVOX）が必要です：「設定 → 声 → ダウンロード」。オンラインの声はアプリで測《はか》れません。');
    if (_deviceShipped != true) throw ReferenceUnavailable(need);
    final installed = await VoicevoxDevice.instance.installedModels();
    if (installed.isEmpty || !await VoicevoxDevice.instance.dictInstalled()) throw ReferenceUnavailable(need);
    final pack = prefs.packVoice;
    if (pack != null && installed.contains(pack.vvm)) {
      final n = await neutralPackFor(pack, installed);
      if (n != null) {
        final r = await _cachedTts(text, n.style, n.vvm, VvProsody(speed: rate));
        return ReferenceAudio(r.wav, r.moras, 'voicevox');
      }
    }
    final slot = catalog.slot(prefs.selection.slot);
    final e = slot.emotion('neutral');
    if (installed.contains(e.vvm)) {
      final r = await _cachedTts(text, e.style, e.vvm, VvProsody(speed: e.speed * rate, pitch: e.pitch, intonation: e.intonation, volume: e.volume, pause: e.pause));
      return ReferenceAudio(r.wav, r.moras, 'voicevox');
    }
    final voices = await VoiceModels.voices(installed, modelsDir: await VoicevoxDevice.instance.modelsDir());
    final any = voices.where((v) => isNeutralStyleName(v.styleName)).firstOrNull;
    if (any == null) throw ReferenceUnavailable(need);
    final r = await _cachedTts(text, any.style, any.vvm, VvProsody(speed: rate));
    return ReferenceAudio(r.wav, r.moras, 'voicevox');
  }

  /// The NEUTRAL style of the same speaker as [p] (the AI helper and the pronunciation lab never use emotional or
  /// seductive styles). [p] itself when it is already neutral; null when the speaker has no installed neutral style.
  Future<PackVoice?> neutralPackFor(PackVoice p, [Set<String>? installed]) async {
    if (isNeutralStyleName(p.styleName)) return p;
    try {
      final inst = installed ?? await VoicevoxDevice.instance.installedModels();
      final voices = await VoiceModels.voices(inst, modelsDir: await VoicevoxDevice.instance.modelsDir());
      return voices.where((v) => v.speaker == p.speaker && isNeutralStyleName(v.styleName)).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  /// Test seam: the Mecari analysis used by [readingPlan] (null = none).
  @visibleForTesting
  Future<MecariAnalysis?> Function(String text)? mecariOverride;

  /// The reading plan for [text] (reading_guard.dart): correction dictionary, then Mecari (bundled content, or the
  /// on-device model when downloaded; at most 1.5 s, else the dictionary alone). Never throws.
  Future<ReadingPlan> readingPlan(String text) async {
    final dict = await ReadingCorrections.load();
    if (ReadingGuard.kanaOnly(text)) return ReadingPlan(text, text, text, complete: true);
    MecariAnalysis? a;
    try {
      a = await (mecariOverride ?? (String t) => Mecari.analyze(t))(text).timeout(const Duration(milliseconds: 1500));
    } catch (_) {}
    final plan = ReadingGuard.plan(text, mecari: a, corrections: dict);
    if (!plan.complete) debugPrint('[voice] reading not fully known (no Mecari reading): «$text»');
    return plan;
  }

  /// Device synthesis with a disk cache (temp dir «vv/»): the same sentence in the same voice plays instantly
  /// the second time.
  Future<VvResult> _cachedTts(String text, int style, String vvm, VvProsody pr0) async {
    // the sheet's pitch (−1…+1 → VOICEVOX pitch scale ±0.15) on top of the voice's own design
    final pr = prefs.pitch == 0 ? pr0 : VvProsody(speed: pr0.speed, pitch: (pr0.pitch + prefs.pitch * 0.15).clamp(-0.15, 0.15).toDouble(), intonation: pr0.intonation, volume: pr0.volume, pre: pr0.pre, post: pr0.post, pause: pr0.pause);
    final disk = await _diskCache();
    final plan = await readingPlan(text);
    final key = audioKey(['voicevox', text, plan.kanaText, style, vvm, pr.speed, pr.pitch, pr.intonation, pr.volume, pr.pause]);
    final hit = await disk?.read(key);
    if (hit != null) return VvResult(hit.wav, hit.moras);
    final o = engineTtsOverride;
    final r = o != null ? await o(text, style, vvm, pr) : await VoicevoxDevice.instance.tts(text, style, vvm, pr, kanaText: plan.kanaText, expected: plan.expected);
    unawaited(disk?.write(key, CachedAudio(r.wav, r.moras)));
    return r;
  }

  int _onlineWrites = 0;

  /// Size caps of the online-voice disk caches (Gemini «tts/», Edge «edge/»): checked on the first write and
  /// every 20th after, so the folders never grow without bound (and lookups never slow down).
  static const onlineCacheMaxFiles = 300, onlineCacheMaxBytes = 40 << 20;
  void _pruneOnline(Directory dir) {
    if (_onlineWrites++ % 20 == 0) {
      unawaited(pruneAudioDirInBackground(dir, maxFiles: onlineCacheMaxFiles, maxBytes: onlineCacheMaxBytes));
    }
  }

  Future<Uint8List> _gemini(String text, VoiceSlot slot, String emotion, String model, String lang) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'tts'));
    await dir.create(recursive: true);
    final key = sha1.convert(utf8.encode(['gemini', text, slot.geminiVoice, emotion, model, lang].join('|'))).toString();
    final f = File(p.join(dir.path, '$key.wav'));
    final mem = memCache.get('gemini:$key');
    if (mem != null) return mem.wav;
    if (await f.exists()) return f.readAsBytes();
    final j = await api!.tts({'text': text, 'voice': slot.geminiVoice ?? 'ja-jp-assistant-4', 'style': _geminiStyle[emotion] ?? '', 'model': model, 'lang': lang});
    final bytes = base64Decode(j['audio_b64'] as String);
    // a provider that silently left words out is not cached, and the caller falls back to a full engine
    if (looksTruncated(text, decodeWavDurationMs(bytes))) throw StateError(tr('صدای آنلاین بخشی از متن را نخواند', 'オンラインの声が文の一部を読みませんでした'));
    memCache.put('gemini:$key', CachedAudio(bytes, const []));
    unawaited(f.writeAsBytes(bytes).then((_) => _pruneOnline(dir), onError: (_) {}));
    return bytes;
  }

  Future<Uint8List> _neural(String text, String voice, double rate) async {
    final key = audioKey(['edge', voice, rate, if (prefs.pitch != 0) 'pitch:${prefs.pitch}', text]);
    final mem = memCache.get(key);
    if (mem != null) return mem.wav;
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'edge'));
    final f = File(p.join(dir.path, '$key.mp3'));
    if (await f.exists()) return f.readAsBytes();
    final j = await (api! as NeuralVoiceApi).ttsNeural({'text': text, 'voice': voice, 'rate': edgeRatePercent(rate), if (prefs.pitch != 0) 'pitch': (prefs.pitch * 15).round()});
    final bytes = base64Decode(j['audio_b64'] as String);
    // MP3 at 48 kbit/s: a reply far too short for the text means words were dropped → fall back, never cache it
    if (looksTruncated(text, bytes.length * 8 ~/ 48)) throw StateError(tr('صدای آنلاین بخشی از متن را نخواند', 'オンラインの声が文の一部を読みませんでした'));
    memCache.put(key, CachedAudio(bytes, const []));
    unawaited(() async {
      try {
        await dir.create(recursive: true);
        await f.writeAsBytes(bytes);
        _pruneOnline(dir);
      } catch (_) {}
    }());
    return bytes;
  }

  Future<void> _playMp3(int gen, SpeakRequest r, Uint8List mp3, String engine) async {
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_play_${gen % 4}.mp3'));
    await f.writeAsBytes(mp3);
    if (gen != _gen) return;
    state.value = Playback(key: r.key, loading: true, durMs: mp3.length * 8 ~/ 48, engine: engine, fallback: _notice != null, notice: _notice);
    await _listen(gen, r);
    await player.setPlaybackRate(1.0);
    _markFirstSound(engine);
    await player.setVolume(prefs.volume);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  Future<void> _playAsset(int gen, SpeakRequest r, ClipInfo c, double rate, String engine, {bool fallback = false}) async {
    state.value = Playback(key: r.key, loading: true, moras: c.moras, durMs: c.ms, engine: engine, fallback: fallback || _notice != null, notice: _notice);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    final src = await clipSource(c.asset);
    _markFirstSound(engine);
    await player.play(src);
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  Future<void> _playIrodori(int gen, SpeakRequest r, IrodoriClip c, double rate) async {
    state.value = Playback(key: r.key, loading: true, moras: c.moras, durMs: c.ms, engine: 'irodori');
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    _markFirstSound('irodori');
    await player.setVolume(prefs.volume);
    await player.play(DeviceFileSource(c.path));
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
    state.value = Playback(key: r.key, loading: true, moras: a.moras, durMs: decodeWavDurationMs(a.wav), engine: engine, fallback: fallback || _notice != null, notice: _notice);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    _markFirstSound(engine);
    await player.setVolume(prefs.volume);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  /// A bundled clip (Ogg Opus) as something the player opens. Windows: decoded to WAV first (Media Foundation
  /// cannot be relied on for Ogg Opus), cached in the temp folder; elsewhere the asset itself.
  static Future<Source> clipSource(String asset) async {
    if (hostOs != 'windows' || !asset.endsWith('.ogg')) return AssetSource(asset);
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_clips', '${asset.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}.wav'));
    if (!f.existsSync()) {
      final data = await rootBundle.load('assets/$asset');
      final wav = await compute(_oggToWav, (data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), NativeLibs.path('opus')));
      f.parent.createSync(recursive: true);
      await f.writeAsBytes(wav, flush: true);
    }
    return DeviceFileSource(f.path);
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
      if (gen == _gen) state.value = state.value.copyWith(posMs: d.inMilliseconds + KaraokeSync.offsetMs, playing: true, loading: false);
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
    // Linux has no flutter_tts implementation (no system speech engine API); say so instead of a plugin error.
    if (_tts == null && hostOs == 'linux') throw StateError(tr('لینوکس موتور گفتار سیستمی ندارد', 'Linux にはシステムの読み上げがありません'));
    final t = _tts ??= FlutterTts();
    await t.setLanguage(r.lang == 'en' ? 'en-US' : 'ja-JP');
    await t.setSpeechRate(0.5 * rate);
    // pitch / volume are extras: an engine (or test double) without them must not stop the phone voice
    try {
      await t.setPitch(1.0 + prefs.pitch * 0.3);
      await t.setVolume(prefs.volume);
    } catch (_) {}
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
    state.value = Playback(key: r.key, loading: false, playing: true, engine: 'phone', fallback: fallback || _notice != null, notice: _notice);
    _markFirstSound('phone');
    final res = await t.speak(r.text);
    if (res != 1 && res != null && res != true) throw StateError(trp('TTS گوشی پاسخ نداد', '端末《たんまつ》の読み上げが応答しませんでした'));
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
  _Piece(this.bytes, this.moras, this.engine, {this.mp3 = false, this.rate = 1.0, this.src = '', this.fallback = false, this.faWords = const [], this.segments = const []});

  /// Pieces joined into this one sound ([joinPieces]): (startMs, charOffset, charLen, durMs, moras) of each, for
  /// karaoke. Empty for a single piece.
  final List<(int, int, int, int, List<(String, int, int)>)> segments;

  /// Persian word timings of this piece: (origStart, origEnd, startMs, endMs) in the request's original text.
  final List<(int, int, int, int)> faWords;
  _Piece withFaWords(List<(int, int, int, int)> w) => _Piece(bytes, const [], engine, mp3: mp3, rate: rate, src: src, fallback: fallback, faWords: w);
  final String src;
  final bool fallback;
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

Uint8List _oggToWav((Uint8List, String) a) => OggOpusDecoder.open(a.$2).toWav(a.$1);

Uint8List _applyChain((Uint8List, List<String>) a) {
  final pcm = decodeWav(a.$1);
  var x = pcm.samples;
  for (final id in a.$2) {
    x = id.startsWith('emotion:') ? emotionFx(id.substring(8), x, pcm.sampleRate) : (effectById(id)?.run(x, pcm.sampleRate) ?? x);
  }
  return encodeWav(Pcm(x, pcm.sampleRate));
}

/// The emotion as the speaker's real VOICEVOX style: its own style when the catalog marks it native, else the
/// speaker's normal style. Never a prosody imitation.
EmotionParams realStyleFor(VoiceSlot slot, String emotion) {
  final e = slot.emotions[emotion];
  if (e != null && e.native) return e;
  return slot.emotion('neutral');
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

/// The Gemini TTS model a Japanese/English utterance may use: the one the user picked for the voice, or — engine
/// «خودکار» only, and never with [freeOnly] — the lighter Flash-Lite TTS as the last online fallback.
String? geminiTtsModelFor(VoiceEngine engine, {bool freeOnly = false}) {
  if (engine.geminiModel != null) return engine.geminiModel;
  if (freeOnly) return null;
  return engine == VoiceEngine.auto ? 'gemini-3.8-flash-lite-tts' : null;
}
