// The user's voice choices and the local voice counters shown in Reports → صدا.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_models.dart';
import 'voice_policy.dart';
import '../core/mode/app_side.dart';

/// Engine a character speaks with. `auto` = bundled clip → on-device VOICEVOX → Gemini (if chosen) → phone.
/// (Stored by index: append new engines at the end.)
enum VoiceEngine { auto, voicevox, gemini, geminiLite, phone, irodori }

extension VoiceEngineX on VoiceEngine {
  String get fa => switch (this) {
    VoiceEngine.auto => tr('خودکار (بهترین در دسترس)', '自動（使える中でいちばん良いもの）'),
    VoiceEngine.voicevox => trp('VOICEVOX روی گوشی', '端末《たんまつ》の VOICEVOX'),
    VoiceEngine.gemini => tr('Gemini 3.8 Flash TTS (آنلاین)', 'Gemini 3.8 Flash TTS（オンライン）'),
    VoiceEngine.geminiLite => tr('Gemini 3.8 Flash-Lite TTS (آنلاین)', 'Gemini 3.8 Flash-Lite TTS（オンライン）'),
    VoiceEngine.phone => trp('صدای گوشی', '端末《たんまつ》の声'),
    VoiceEngine.irodori => tr('Irodori (کلیپ‌های آماده‌ی گفت‌وگوها؛ متن آزاد با موتور همیشگی)', 'Irodori（会話の録音ずみ音声。自由な文はいつものエンジン）'),
  };
  String? get geminiModel => switch (this) {
    VoiceEngine.gemini => 'gemini-3.8-flash-tts',
    VoiceEngine.geminiLite => 'gemini-3.8-flash-lite-tts',
    _ => null,
  };
}

class VoiceSelection {
  const VoiceSelection({this.slot = 'f_young', this.emotion = 'neutral', this.effect = 'none'});
  final String slot;
  final String emotion;
  final String effect;
  VoiceSelection copyWith({String? slot, String? emotion, String? effect}) =>
      VoiceSelection(slot: slot ?? this.slot, emotion: emotion ?? this.emotion, effect: effect ?? this.effect);
  Map<String, String> toJson() => {'slot': slot, 'emotion': emotion, 'effect': effect};
  factory VoiceSelection.fromJson(Map<String, dynamic> j) =>
      VoiceSelection(slot: j['slot'] as String? ?? 'f_young', emotion: j['emotion'] as String? ?? 'neutral', effect: j['effect'] as String? ?? 'none');
  @override
  bool operator ==(Object o) => o is VoiceSelection && o.slot == slot && o.emotion == emotion && o.effect == effect;
  @override
  int get hashCode => Object.hash(slot, emotion, effect);
}

class VoicePrefs extends ChangeNotifier {
  VoicePrefs(this._p);
  final SharedPreferences _p;

  static Future<VoicePrefs> load() async => VoicePrefs(await SharedPreferences.getInstance());

  VoiceSelection get selection {
    final raw = _p.getString('voice.sel');
    if (raw == null) return const VoiceSelection();
    try {
      return VoiceSelection.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const VoiceSelection();
    }
  }

  Future<void> setSelection(VoiceSelection s) async {
    await _p.setString('voice.sel', jsonEncode(s.toJson()));
    notifyListeners();
  }

  /// The app-wide on-device voice (a speaker/style from a downloaded model), or null for the catalog voice
  /// ([selection]). When set, every Japanese line that is not a story character's own voice is synthesised on
  /// the phone with it (cached), instead of the bundled pre-rendered clip.
  PackVoice? get packVoice {
    final raw = _p.getString('voice.pack');
    if (raw == null) return null;
    try {
      final v = PackVoice.fromJson(jsonDecode(raw));
      // product rule (voice_policy.dart): a seductive style saved by an older version is never used again
      return v == null || !styleAllowed(v.speaker, v.styleName) ? null : v;
    } catch (_) {
      return null;
    }
  }

  Future<void> setPackVoice(PackVoice? v) async {
    if (v != null && !styleAllowed(v.speaker, v.styleName)) v = null;
    if (v != null && !emotionAllowed(v.speaker, selection.emotion)) {
      await _p.setString('voice.sel', jsonEncode(selection.copyWith(emotion: 'neutral').toJson()));
    }
    if (v == null) {
      await _p.remove('voice.pack');
    } else {
      await _p.setString('voice.pack', jsonEncode(v.toJson()));
      await _p.remove('voice.neural');
    }
    notifyListeners();
  }

  /// «ترکیب دو حالت»: a second style of the SAME speaker as [packVoice], blended in by [PackMix.rate] (WORLD morph,
  /// world_morph.dart). Null when off, when there is no downloaded voice, or when it belongs to another speaker.
  PackMix? get packMix {
    final v = packVoice;
    final raw = _p.getString('voice.pack_mix');
    if (v == null || raw == null) return null;
    try {
      final m = PackMix.fromJson(jsonDecode(raw));
      if (m == null || m.voice.speaker != v.speaker || m.voice == v || m.rate <= 0) return null;
      return m;
    } catch (_) {
      return null;
    }
  }

  Future<void> setPackMix(PackMix? m) async {
    if (m == null) {
      await _p.remove('voice.pack_mix');
    } else {
      await _p.setString('voice.pack_mix', jsonEncode(m.toJson()));
    }
    notifyListeners();
  }

  /// «صداهای طبیعی‌تر»: an online Microsoft Edge neural voice ('ja-JP-NanamiNeural' / 'ja-JP-KeitaNeural') used
  /// app-wide for Japanese; when it fails the normal chain (downloaded voice, clip, phone) plays instead.
  String? get neuralVoice => _p.getString('voice.neural');
  Future<void> setNeuralVoice(String? id) async {
    if (id == null) {
      await _p.remove('voice.neural');
    } else {
      await _p.setString('voice.neural', id);
      await _p.remove('voice.pack');
    }
    notifyListeners();
  }

  /// Fall back to the phone's TTS when quota runs out or an engine fails (default ON).
  bool get phoneFallback => _p.getBool('voice.fallback') ?? true;
  Future<void> setPhoneFallback(bool v) async {
    await _p.setBool('voice.fallback', v);
    notifyListeners();
  }

  /// On-device VOICEVOX. ON by default since 2026-12-25: it is used only when the engine, the dictionary and the
  /// voice model are on the phone, and any failure falls through to the next engine.
  bool get onDevice => _p.getBool('voice.ondevice') ?? true;
  Future<void> setOnDevice(bool v) async {
    await _p.setBool('voice.ondevice', v);
    notifyListeners();
  }

  /// Slow playback for learners (0.7×) — affects synthesis speed and clip playback rate.
  bool get slow => _p.getBool('voice.slow') ?? false;
  Future<void> setSlow(bool v) async {
    await _p.setBool('voice.slow', v);
    await _p.remove('voice.speed'); // the «آهسته» chip and the speed slider are one setting
    notifyListeners();
  }

  // ───── the global voice sheet (long-press any speaker button, voice_sheet.dart)

  /// Allowed speeds (the sheet's steps; the AI's voice_speed action uses the same list).
  static const speeds = [0.5, 0.75, 1.0, 1.25, 1.5];

  /// Playback / synthesis speed for every voice: the sheet's value, else «آهسته» (0.72), else 1.
  double get rate {
    final v = _p.getDouble('voice.speed');
    if (v != null) return v.clamp(0.5, 2.0);
    return slow ? 0.72 : 1.0;
  }

  Future<void> setRate(double v) async {
    final x = v.clamp(0.5, 2.0).toDouble();
    await _p.setDouble('voice.speed', x);
    await _p.setBool('voice.slow', x < 0.95);
    notifyListeners();
  }

  /// Pitch, −1 … +1 (0 = the voice as designed). Applied by VOICEVOX (pitch scale ±0.15), Edge (±15%) and the
  /// phone's voice; Piper, Gemini and the bundled clips keep their own pitch (the sheet says so).
  double get pitch => (_p.getDouble('voice.pitch') ?? 0).clamp(-1.0, 1.0);
  Future<void> setPitch(double v) async {
    await _p.setDouble('voice.pitch', v.clamp(-1.0, 1.0).toDouble());
    notifyListeners();
  }

  /// Volume of the app's voices, 0.2 … 1 (the player's volume; the phone's own volume still applies).
  double get volume => (_p.getDouble('voice.volume') ?? 1).clamp(0.2, 1.0);
  Future<void> setVolume(double v) async {
    await _p.setDouble('voice.volume', v.clamp(0.2, 1.0).toDouble());
    notifyListeners();
  }

  /// Read new answers / lines aloud by themselves (AI answers, conversation replies). Default off.
  bool get autoPlay => _p.getBool('voice.autoplay') ?? false;
  Future<void> setAutoPlay(bool v) async {
    await _p.setBool('voice.autoplay', v);
    notifyListeners();
  }

  /// Speech input: send the RECORDING to Gemini for transcription when the phone has no recognizer for the
  /// language. OFF by default: normally the phone's own speech recognition makes text and only text is sent.
  bool get sttGeminiFallback => _p.getBool('voice.stt.gemini') ?? false;
  Future<void> setSttGeminiFallback(bool v) async {
    await _p.setBool('voice.stt.gemini', v);
    notifyListeners();
  }

  bool get loop => _p.getBool('voice.loop') ?? false;
  Future<void> setLoop(bool v) async {
    await _p.setBool('voice.loop', v);
    notifyListeners();
  }

  /// Every dialogue line with an Irodori clip (downloaded pack) plays it, whatever each character's engine is.
  bool get irodoriDialogues => _p.getBool('voice.irodori.dialogues') ?? false;
  Future<void> setIrodoriDialogues(bool v) async {
    await _p.setBool('voice.irodori.dialogues', v);
    notifyListeners();
  }

  VoiceEngine engineFor(String slot) {
    final i = _p.getInt('voice.engine.$slot');
    return i == null || i < 0 || i >= VoiceEngine.values.length ? VoiceEngine.auto : VoiceEngine.values[i];
  }

  Future<void> setEngineFor(String slot, VoiceEngine e) async {
    await _p.setInt('voice.engine.$slot', e.index);
    notifyListeners();
  }

  // ───── local counters (Reports → صدا)
  String get _day => DateTime.now().toIso8601String().substring(0, 10);
  Map<String, int> get countsToday {
    final raw = _p.getString('voice.counts');
    if (raw == null) return {};
    final j = jsonDecode(raw) as Map<String, dynamic>;
    if (j['day'] != _day) return {};
    return {for (final e in (j['c'] as Map).entries) e.key as String: (e.value as num).toInt()};
  }

  Future<void> count(String key) async {
    final c = countsToday;
    c[key] = (c[key] ?? 0) + 1;
    await _p.setString('voice.counts', jsonEncode({'day': _day, 'c': c}));
  }

  int get fallbacksToday => countsToday['fallback'] ?? 0;
}
