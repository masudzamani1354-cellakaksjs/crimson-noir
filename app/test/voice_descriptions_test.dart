// Persian names, voice descriptions (only from a source) and translated style names for every VOICEVOX speaker.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/voice_descriptions.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final metas = jsonDecode(File('assets/voice/vvm_metas.json').readAsStringSync()) as Map<String, dynamic>;
  final d = VoiceDescriptions.parse(File(VoiceDescriptions.asset).readAsStringSync());
  final speakers = <String, Set<String>>{};
  for (final m in (metas['models'] as Map).values) {
    for (final s in VoiceModels.parseSpeakers((m as Map)['speakers'])) {
      (speakers[s.name] ??= {}).addAll(s.styles.map((x) => x.$1));
    }
  }

  test('every downloadable speaker has a Persian name; a description always carries its source', () {
    expect(speakers.length, greaterThan(40));
    for (final n in speakers.keys) {
      final e = d.of(n);
      expect(e, isNotNull, reason: n);
      expect(e!.fa, isNotEmpty, reason: n);
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(e.fa), isTrue, reason: '$n: ${e.fa}');
      if (e.descFa != null) expect(e.source, startsWith('https://voicevox.hiroshiba.jp/product/'), reason: n);
    }
    // a voice the official site describes without a voice phrase: only the name
    expect(d.of('里石ユカ')!.descFa, isNull);
    expect(d.of('四国めたん')!.line, 'شیکوکو مِتان · صدایی واضح و محکم');
  });

  test('every style name of every model is translated', () {
    for (final e in speakers.entries) {
      for (final st in e.value) {
        expect(styleNameFa(st), isNot(st), reason: '${e.key} / $st');
      }
    }
    expect(styleNameFa('ノーマル'), 'معمولی');
    expect(styleNameFa('あまあま'), 'شیرین/لوس');
    expect(styleNameFa('ツンツン'), 'تند/بداخلاق');
    expect(styleNameFa('ささやき'), 'نجوا');
    expect(styleNameFa('ヒソヒソ'), 'پچ‌پچ');
    expect(styleNameFa('セクシー'), 'اغواگر');
  });

  testWidgets('SpeakerBlurb renders RTL: name · description, then the styles', (t) async {
    VoiceDescriptions.debugUse(d);
    addTearDown(() => VoiceDescriptions.debugUse(null));
    await t.pumpWidget(MaterialApp(
      theme: CNTheme.dark(),
      home: const Scaffold(body: SpeakerBlurb(speaker: 'ずんだもん', styles: ['ノーマル', 'あまあま'])),
    ));
    expect(find.text('زونداموْن · صدایی بچگانه و نسبتاً زیر'), findsOneWidget);
    expect(find.text('حالت‌ها: معمولی، شیرین/لوس'), findsOneWidget);
    expect(Directionality.of(t.element(find.byKey(const Key('blurb-ずんだもん')))), TextDirection.rtl);
  });
}
