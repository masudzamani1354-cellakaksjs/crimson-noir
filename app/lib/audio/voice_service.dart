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
import 'dsp/effects.dart';
import 'dsp/wav.dart';
import 'engines/voicevox_device.dart';
import 'engines/voicevox_ffi.dart';
import 'voice_catalog.dart';
import 'voice_descriptions.dart';
import 'voice_models.dart';
import 'voice_prefs.dart';

final RegExp _persian = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

class SpeakRequest {
  SpeakRequest(this.text, {this.lang = 'ja', this.clipId, this.voice, String? key, this.clipSlotSuffix = false, this.pack, this.character = false})
      : key = key ?? text;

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
  'sultry': 'low, sultry, teasing (not explicit)',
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
  SpeakRequest? _last;
  int _gen = 0;
  bool? _deviceShipped;

  static Future<VoiceService> init({VoiceApi? api}) async {
    final s = VoiceService(prefs: await VoicePrefs.load(), catalog: await VoiceCatalog.load(), api: api);
    await s.clips.load();
    await VoiceDescriptions.load();
    _instance = s;
    return s;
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
    await stop();
    final gen = ++_gen;
    _last = r;
    final sel = r.voice ?? prefs.selection;
    final slot = catalog.slot(sel.slot);
    state.value = Playback(key: r.key, loading: true);
    final rate = prefs.slow ? 0.72 : 1.0;
    final engine = prefs.engineFor(slot.id);
    final errors = <String>[];

    // 0) the app-wide on-device voice from a downloaded model (or the one being previewed): synthesised on the
    //    phone (cached) INSTEAD of the bundled clip, so the chosen voice is heard everywhere.
    final pack = r.pack ?? (r.character ? null : prefs.packVoice);
    if (pack != null && r.lang == 'ja' && (r.pack != null || prefs.onDevice)) {
      try {
        final res = await (packSynthOverride ?? _vvPack)(r.text, pack, sel.emotion, rate);
        if (gen != _gen) return;
        await _playWav(gen, r, res.wav, res.moras, sel, null, 'voicevox', fallback: false, applyFx: true);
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
        final wav = await _gemini(r.text, slot, sel.emotion, gm, r.lang);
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
    final base = catalog.slots.any((s) => s.id == 'narrator') ? catalog.slot('narrator') : catalog.slots.first;
    final e = base.emotion(emotion), n = base.emotion('neutral');
    final prosody = VvProsody(
      speed: (e.speed / n.speed) * rate,
      pitch: e.pitch - n.pitch,
      intonation: e.intonation / n.intonation,
      volume: e.volume / n.volume,
      pause: e.pause,
    );
    return _cachedTts(text, v.style, v.vvm, prosody);
  }

  /// Device synthesis with a disk cache (temp dir «vv/»): the same sentence in the same voice plays instantly
  /// the second time.
  Future<VvResult> _cachedTts(String text, int style, String vvm, VvProsody pr) async {
    File? wavF, jsonF;
    try {
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'vv'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final key = sha1.convert(utf8.encode([text, style, vvm, pr.speed, pr.pitch, pr.intonation, pr.volume, pr.pause].join('|'))).toString();
      wavF = File(p.join(dir.path, '$key.wav'));
      jsonF = File(p.join(dir.path, '$key.json'));
      if (wavF.existsSync() && jsonF.existsSync()) {
        final m = jsonDecode(jsonF.readAsStringSync()) as List;
        return VvResult(wavF.readAsBytesSync(), [for (final x in m) ((x as List)[0] as String, (x[1] as num).toInt(), (x[2] as num).toInt())]);
      }
    } catch (_) {
      wavF = jsonF = null;
    }
    final r = await VoicevoxDevice.instance.tts(text, style, vvm, pr);
    try {
      await wavF?.writeAsBytes(r.wav, flush: true);
      await jsonF?.writeAsString(jsonEncode([for (final m in r.moras) [m.$1, m.$2, m.$3]]));
    } catch (_) {}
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
    if (f.existsSync()) return f.readAsBytes();
    final j = await api!.tts({'text': text, 'voice': slot.geminiVoice ?? 'ja-jp-assistant-4', 'style': _geminiStyle[emotion] ?? '', 'model': model, 'lang': lang});
    final bytes = base64Decode(j['audio_b64'] as String);
    await f.writeAsBytes(bytes);
    return bytes;
  }

  Future<void> _playAsset(int gen, SpeakRequest r, ClipInfo c, double rate, String engine, {bool fallback = false}) async {
    state.value = Playback(key: r.key, loading: true, moras: c.moras, durMs: c.ms, engine: engine, fallback: fallback);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    await player.play(AssetSource(c.asset));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
  }

  Future<void> _playWav(int gen, SpeakRequest r, Uint8List wav, List<(String, int, int)> moras0, VoiceSelection sel, VoiceSlot? slot, String engine, {required bool fallback, bool applyFx = false, double rate = 1.0}) async {
    var bytes = wav;
    var moras = moras0;
    final chain = <String>[
      if (slot?.dsp != null) 'emotion:${slot!.dsp}',
      if (catalog.emotionDsp[sel.emotion] != null && sel.effect == 'none') 'emotion:${catalog.emotionDsp[sel.emotion]}',
      if (sel.effect != 'none') sel.effect,
    ];
    if (applyFx && chain.isNotEmpty) {
      bytes = await compute(_applyChain, (bytes, chain));
      // giant / tiny / glitch change the speech length: keep the karaoke highlight on the word being heard
      moras = scaleMoras(moras, effectTimeScale(chain));
    }
    final f = File(p.join((await getTemporaryDirectory()).path, 'cn_play_${gen % 4}.wav'));
    await f.writeAsBytes(bytes, flush: true);
    final dur = (decodeWavDurationMs(bytes));
    state.value = Playback(key: r.key, loading: true, moras: moras, durMs: dur, engine: engine, fallback: fallback);
    await _listen(gen, r);
    await player.setPlaybackRate(rate);
    await player.play(DeviceFileSource(f.path));
    if (gen == _gen) state.value = state.value.copyWith(playing: true, loading: false);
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

Uint8List _applyChain((Uint8List, List<String>) a) {
  final pcm = decodeWav(a.$1);
  var x = pcm.samples;
  for (final id in a.$2) {
    x = id.startsWith('emotion:') ? emotionFx(id.substring(8), x, pcm.sampleRate) : (effectById(id)?.run(x, pcm.sampleRate) ?? x);
  }
  return encodeWav(Pcm(x, pcm.sampleRate));
}

int decodeWavDurationMs(Uint8List wav) {
  try {
    final pcm = decodeWav(wav);
    return (pcm.seconds * 1000).round();
  } catch (_) {
    return 0;
  }
}
