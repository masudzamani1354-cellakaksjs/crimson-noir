// The voice set (assets/voice/voices.json, built by data/voice/voices_src.py): 12 age/gender slots + narrator
// + virtual idol, each with ≥16 emotions mapped to a VOICEVOX style and prosody.
import 'dart:convert';

import 'package:flutter/services.dart';
import '../core/mode/app_side.dart';

class EmotionParams {
  EmotionParams({required this.style, required this.vvm, required this.speed, required this.pitch, required this.intonation, required this.volume, this.pause = 1, required this.native});
  final int style;
  final String vvm;
  final double speed, pitch, intonation, volume;

  /// Pause scale at punctuation (EMOTION v2): sad/sultry/tired linger, angry/excited clip.
  final double pause;
  final bool native;

  factory EmotionParams.fromJson(Map<String, dynamic> j) => EmotionParams(
    style: (j['style'] as num).toInt(),
    vvm: j['vvm'] as String,
    speed: (j['speed'] as num).toDouble(),
    pitch: (j['pitch'] as num).toDouble(),
    intonation: (j['intonation'] as num).toDouble(),
    volume: (j['volume'] as num).toDouble(),
    pause: (j['pause'] as num?)?.toDouble() ?? 1,
    native: j['native'] == true,
  );
}

class VoiceSlot {
  VoiceSlot({required this.id, required this.gender, required this.age, required this.speaker, required this.credit, required this.vvm, required this.baseStyle, this.geminiVoice, this.dsp, this.labelFa, required this.emotions});
  final String id;
  final String gender; // f | m
  final String age; // child elem teen young adult elder special
  final String speaker;
  final String credit;
  final String vvm;
  final int baseStyle;
  final String? geminiVoice;
  final String? dsp;
  final String? labelFa;
  final Map<String, EmotionParams> emotions;

  EmotionParams emotion(String id) => emotions[id] ?? emotions['neutral']!;

  factory VoiceSlot.fromJson(Map<String, dynamic> j) => VoiceSlot(
    id: j['id'] as String,
    gender: j['gender'] as String,
    age: j['age'] as String,
    speaker: j['speaker'] as String,
    credit: j['credit'] as String,
    vvm: j['vvm'] as String,
    baseStyle: (j['base_style'] as num).toInt(),
    geminiVoice: j['gemini_voice'] as String?,
    dsp: j['dsp'] as String?,
    labelFa: j['label_fa'] as String?,
    emotions: {for (final e in (j['emotions'] as Map).entries) e.key as String: EmotionParams.fromJson((e.value as Map).cast<String, dynamic>())},
  );
}

class VoiceCatalog {
  VoiceCatalog({required this.slots, required Map<String, String> emotionsFa, required this.emotionDsp, required Map<String, String> agesFa, required this.bundledVvms, required this.vvmUrl, required this.vvmSizesMb, this.previewJa = const {}})
      : _emotionsFa = emotionsFa,
        _agesFa = agesFa;
  final List<VoiceSlot> slots;
  final Map<String, String> _emotionsFa;

  /// Emotion names in the side's language (the Japanese side reads them from kJaCatalog).
  Map<String, String> get emotionsFa => isJaSide ? {for (final e in _emotionsFa.entries) e.key: loc(e.value)} : _emotionsFa;

  /// Preview sentence per emotion (voice picker); each slot × emotion has a bundled clip 'pv.<slot>.<emotion>'.
  final Map<String, String> previewJa;
  final Map<String, String?> emotionDsp;
  final Map<String, String> _agesFa;
  Map<String, String> get agesFa => isJaSide ? {for (final e in _agesFa.entries) e.key: loc(e.value)} : _agesFa;
  final List<String> bundledVvms;
  final String vvmUrl;
  final Map<String, int> vvmSizesMb;

  static const gendersFa = {'f': 'مؤنث', 'm': 'مذکر'};

  VoiceSlot slot(String id) => slots.firstWhere((s) => s.id == id, orElse: () => slots.first);
  VoiceSlot? find(String gender, String age) {
    for (final s in slots) {
      if (s.gender == gender && s.age == age) return s;
    }
    return null;
  }

  /// Preview request parts for a voice: (sentence, bundled clip id, emotion actually used). A slot without the
  /// emotion (children have no «sultry») previews its neutral voice.
  (String, String, String) preview(String slotId, String emotion) {
    final s = slot(slotId);
    final e = s.emotions.containsKey(emotion) ? emotion : 'neutral';
    return (previewJa[e] ?? previewJa['neutral'] ?? 'こんにちは。私の声、どうですか？', 'pv.${s.id}.$e', e);
  }

  String slotLabelFa(VoiceSlot s) => s.labelFa != null ? loc(s.labelFa!) : '${loc(gendersFa[s.gender] ?? '')} · ${agesFa[s.age] ?? s.age}';

  /// Every distinct character credit ("VOICEVOX:Name"), for the credits screen.
  List<(String, String)> get credits {
    final seen = <String>{};
    return [
      for (final s in slots)
        if (seen.add(s.credit)) (s.credit, slotLabelFa(s)),
    ];
  }

  static VoiceCatalog? _cached;
  static VoiceCatalog? get cached => _cached;

  static Future<VoiceCatalog> load([AssetBundle? bundle]) async {
    if (_cached != null) return _cached!;
    final raw = await (bundle ?? rootBundle).loadString('assets/voice/voices.json');
    return _cached = parse(raw);
  }

  static VoiceCatalog parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return VoiceCatalog(
      slots: [for (final s in j['slots'] as List) VoiceSlot.fromJson((s as Map).cast<String, dynamic>())],
      emotionsFa: {for (final e in j['emotions'] as List) (e as Map)['id'] as String: e['fa'] as String},
      emotionDsp: {for (final e in j['emotions'] as List) (e as Map)['id'] as String: e['dsp'] as String?},
      agesFa: {for (final a in j['ages'] as List) (a as Map)['id'] as String: a['fa'] as String},
      bundledVvms: [for (final v in (j['on_device_bundled'] as List? ?? const [])) v as String],
      vvmUrl: j['vvm_url'] as String? ?? '',
      vvmSizesMb: {for (final e in ((j['vvm_sizes_mb'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt()},
      previewJa: {for (final e in j['emotions'] as List) if ((e as Map)['preview'] != null) e['id'] as String: e['preview'] as String},
    );
  }
}
