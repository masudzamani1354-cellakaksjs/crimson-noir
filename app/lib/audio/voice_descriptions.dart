// Persian names and voice descriptions for the voice picker and the model download list (user feedback 2026-12-26).
// Data: assets/voice/voice_descriptions_fa.json — for VOICEVOX, a Persian translation of the official voice
// description on each character's page (voicevox.hiroshiba.jp/product/…); a voice with no source gets only its
// transliteration. Style names are translated by [styleNameFa] (voice_models.dart). Nothing is invented here.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import 'voice_models.dart';
import '../core/mode/app_side.dart';

class VoiceDescription {
  const VoiceDescription({required this.fa, this.descFa, this.genderFa, this.source});
  /// The name in Persian letters.
  final String fa;
  /// What the voice sounds like (translated from the official description); null when there is no source.
  final String? descFa;
  final String? genderFa;
  final String? source;

  static VoiceDescription? fromJson(Object? j) {
    if (j is! Map || j['fa'] is! String) return null;
    return VoiceDescription(fa: j['fa'] as String, descFa: j['desc_fa'] as String?, genderFa: j['gender_fa'] as String?, source: j['source'] as String?);
  }

  /// «شیکوکو مِتان · صدایی واضح و محکم» (gender first when the source gives it).
  String get line => [fa, if (genderFa != null) genderFa!, if (descFa != null) descFa!].join(' · ');
}

class VoiceDescriptions {
  VoiceDescriptions._(this.speakers, this.edge);
  final Map<String, VoiceDescription> speakers;
  final Map<String, VoiceDescription> edge;

  static VoiceDescriptions? _i;
  static VoiceDescriptions get cached => _i ?? VoiceDescriptions._(const {}, const {});
  static const asset = 'assets/voice/voice_descriptions_fa.json';

  static VoiceDescriptions parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    Map<String, VoiceDescription> read(Object? m) => {
      if (m is Map)
        for (final e in m.entries)
          if (VoiceDescription.fromJson(e.value) != null) e.key as String: VoiceDescription.fromJson(e.value)!,
    };
    return VoiceDescriptions._(read(j['speakers']), read(j['edge']));
  }

  static Future<VoiceDescriptions> load([AssetBundle? bundle]) async {
    if (_i != null) return _i!;
    try {
      return _i = parse(await (bundle ?? rootBundle).loadString(asset));
    } catch (_) {
      return _i = VoiceDescriptions._(const {}, const {});
    }
  }

  @visibleForTesting
  static void debugUse(VoiceDescriptions? d) => _i = d;

  VoiceDescription? of(String speaker) => speakers[speaker];
}

/// A speaker's Persian line under its Japanese name: transliteration · (gender ·) description, then the styles
/// translated. RTL, CN tokens only.
class SpeakerBlurb extends StatelessWidget {
  const SpeakerBlurb({super.key, required this.speaker, this.styles = const [], this.description});
  final String speaker;
  final List<String> styles;
  /// Overrides the lookup (tests, Edge voices).
  final VoiceDescription? description;

  @override
  Widget build(BuildContext context) {
    final d = description ?? VoiceDescriptions.cached.of(speaker);
    final st = [for (final s in styles) styleNameFa(s)].toSet().toList();
    return Directionality(
      textDirection: AppSide.of(context).textDirection, // the styles line is the side's language
      child: Column(
        key: Key('blurb-$speaker'),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d != null) Text(d.line, textDirection: textDirOf(d.line), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: CN.accentText, height: 1.6)),
          if (st.isNotEmpty) Text(tr('حالت‌ها: ${st.join('، ')}', 'スタイル：${st.join('、')}'), style: TextStyle(fontSize: 12, color: CN.textDim, height: 1.6)),
        ],
      ),
    );
  }
}
