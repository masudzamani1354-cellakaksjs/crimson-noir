// PRODUCT RULE (2026-12-26): no voice, style or preset may combine a minor / school-age character with a seductive
// style. Seductive (セクシー, «اغواگر» sultry) only on speakers that are officially adults on their official VOICEVOX
// profile (lib/audio/voice_policy.dart); no school-age labels («دبستانی», «دبیرستانی») anywhere in the voice UI or
// dialogue casts; «…/عشوه‌گر» is gone.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_policy.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts, tone;

const _schoolLabels = ['دبستانی', 'دبیرستانی'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final voicesJson = jsonDecode(File('assets/voice/voices.json').readAsStringSync()) as Map<String, dynamic>;
  final cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
  final metas = jsonDecode(File('assets/voice/vvm_metas.json').readAsStringSync()) as Map<String, dynamic>;
  // every style id → (speaker, style name) of the models the app offers
  final styleOf = <int, (String, String)>{};
  final rawSpeakers = <String, List<String>>{};
  for (final m in (metas['models'] as Map).values) {
    for (final sp in (m as Map)['speakers'] as List) {
      for (final st in (sp as Map)['styles'] as List) {
        styleOf[(st as List)[1] as int] = (sp['name'] as String, st[0] as String);
        (rawSpeakers[sp['name'] as String] ??= []).add(st[0] as String);
      }
    }
  }
  bool minorOrStudent(String speaker) {
    final p = kOfficialProfiles[speaker];
    return p == null || p.under18 || p.student;
  }

  test('every offered VOICEVOX speaker has its official profile on file; adults are 18+, never students or under 18', () {
    for (final s in rawSpeakers.keys) {
      if (s.startsWith('女声') || s.startsWith('男声')) continue; // VOICEVOX Nemo: no character profile → never adult
      expect(kOfficialProfiles.containsKey(s), isTrue, reason: '$s: add its official age (voicevox.hiroshiba.jp/dormitory)');
    }
    for (final e in kOfficialProfiles.entries) {
      if (e.value.adult) {
        expect(e.value.under18 || e.value.student, isFalse, reason: e.key);
      }
    }
    expect(isOfficialAdult('四国めたん'), isFalse); // 17 歳, 高等部二年生
    expect(isOfficialAdult('ずんだもん'), isFalse);
    expect(isOfficialAdult('九州そら'), isFalse); // 0 歳 (外見年齢は17歳)
    expect(isOfficialAdult('春日部つむぎ'), isFalse); // 18 but a high-school student
    expect(isOfficialAdult('青山龍星'), isTrue);
    expect(isOfficialAdult('VOICEVOX Nemo 女声6'), isFalse);
  });

  test('no speaker officially under 18 or labelled a student exposes a seductive style (catalog, models, presets)', () {
    // 1) the ready-made voices: no sultry preset and no native セクシー style on such a speaker
    for (final s in cat.slots) {
      final adult = isOfficialAdult(s.speaker);
      expect(s.emotions.containsKey('sultry'), adult, reason: '${s.id} ${s.speaker}');
      final j = (voicesJson['slots'] as List).firstWhere((x) => x['id'] == s.id) as Map;
      expect(j['official_adult'], adult, reason: s.id);
      for (final e in s.emotions.entries) {
        final st = styleOf[e.value.style];
        if (st != null && kSeductiveStyleNames.contains(st.$2)) {
          expect(adult, isTrue, reason: '${s.id}.${e.key} uses ${st.$1} ${st.$2}');
        }
      }
      if (minorOrStudent(s.speaker)) {
        expect(s.emotions.keys.where(kSeductiveEmotions.contains), isEmpty, reason: s.id);
      }
    }
    // 2) downloaded models: the parsed speaker table never carries a seductive style of such a speaker
    final parsed = {
      for (final m in (metas['models'] as Map).values)
        for (final sp in VoiceModels.parseSpeakers((m as Map)['speakers'])) sp.name: sp.styles.map((x) => x.$1).toList(),
    };
    for (final e in parsed.entries) {
      if (!isOfficialAdult(e.key)) {
        expect(e.value.where(kSeductiveStyleNames.contains), isEmpty, reason: e.key);
      }
    }
    // the raw models do have them (so the filter is what keeps them out)
    expect(rawSpeakers['四国めたん'], contains('セクシー'));
    expect(parsed['四国めたん'], isNot(contains('セクシー')));
    expect(parsed['九州そら'], isNot(contains('セクシー')));
    expect(parsed['ずんだもん'], isNot(contains('セクシー')));
    // 3) presets on a downloaded voice
    for (final s in kOfficialProfiles.keys.where(minorOrStudent)) {
      expect(emotionAllowed(s, 'sultry'), isFalse, reason: s);
      expect(styleAllowed(s, 'セクシー'), isFalse, reason: s);
    }
    expect(emotionAllowed('青山龍星', 'sultry'), isTrue);
  });

  test('no school-age labels in the voice picker, voice descriptions or dialogue casts; «عشوه‌گر» is gone', () {
    final ages = cat.agesFa.values.join(' ');
    for (final w in _schoolLabels) {
      expect(ages.contains(w), isFalse, reason: w);
      expect(File('assets/voice/voice_descriptions_fa.json').readAsStringSync().contains(w), isFalse, reason: w);
      expect(File('assets/content/dialogues.json').readAsStringSync().contains(w), isFalse, reason: w);
      expect(File('assets/voice/voices.json').readAsStringSync().contains(w), isFalse, reason: w);
    }
    expect(cat.agesFa['teen'], 'صدای روشن و جوان');
    expect(cat.emotionsFa['playful'], 'شیطون / بازیگوش');
    expect(File('assets/voice/voices.json').readAsStringSync().contains('عشوه'), isFalse);
    // dialogue lines: a seductive line only on an officially adult voice; its clip index agrees
    final dl = jsonDecode(File('assets/content/dialogues.json').readAsStringSync()) as Map<String, dynamic>;
    final ix = jsonDecode(File('assets/audio/index_dialogues.json').readAsStringSync()) as Map<String, dynamic>;
    for (final d in dl['dialogues'] as List) {
      for (final l in (d as Map)['lines'] as List) {
        final slot = cat.slot((l as Map)['slot'] as String);
        if (kSeductiveEmotions.contains(l['emotion'])) expect(isOfficialAdult(slot.speaker), isTrue, reason: '${l['id']}');
        final c = ix[l['id']] as Map?;
        if (c != null) expect(c['emotion'], l['emotion'], reason: 'clip ${l['id']} was rendered with another emotion');
      }
    }
    // preview clips: no sultry clip of a non-adult voice is shipped
    final pv = jsonDecode(File('assets/audio/index_preview.json').readAsStringSync()) as Map<String, dynamic>;
    for (final k in pv.keys.where((k) => k.endsWith('.sultry'))) {
      expect(isOfficialAdult(cat.slot(k.split('.')[1]).speaker), isTrue, reason: k);
      expect(File('assets/audio/${(pv[k] as Map)['file']}').existsSync(), isTrue);
    }
    for (final s in cat.slots.where((s) => !isOfficialAdult(s.speaker))) {
      expect(File('assets/audio/pv/pv.${s.id}.sultry.ogg').existsSync(), isFalse, reason: s.id);
    }
  });

  group('prefs and synthesis', () {
    test('a saved seductive downloaded voice of a non-adult is never used; choosing a non-adult voice drops «اغواگر»', () async {
      SharedPreferences.setMockInitialValues({
        'voice.pack': jsonEncode(const PackVoice(vvm: '0.vvm', style: 4, speaker: '四国めたん', styleName: 'セクシー').toJson()),
        'voice.sel': jsonEncode(const VoiceSelection(slot: 'm_adult', emotion: 'sultry').toJson()),
      });
      final prefs = await VoicePrefs.load();
      expect(prefs.packVoice, isNull);
      await prefs.setPackVoice(const PackVoice(vvm: '0.vvm', style: 4, speaker: '四国めたん', styleName: 'セクシー'));
      expect(prefs.packVoice, isNull);
      expect(prefs.selection.emotion, 'sultry', reason: 'a refused voice changes nothing');
      await prefs.setPackVoice(const PackVoice(vvm: '0.vvm', style: 2, speaker: '四国めたん', styleName: 'ノーマル'));
      expect(prefs.packVoice?.id, '0.vvm#2');
      expect(prefs.selection.emotion, 'neutral');
    });

    test('synthesis in a non-adult downloaded voice never applies the sultry preset (even if asked); no preset on any downloaded style', () async {
      SharedPreferences.setMockInitialValues({'voice.ondevice': true});
      final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: FakePlayer(), tts: FakeTts());
      final asked = <String>[];
      vs.packSynthOverride = (text, v, emo, rate) async {
        asked.add('${v.speaker}:$emo');
        return VvResult(tone(), [('こ', 0, 100)]);
      };
      vs.worldShippedOverride = () async => false;
      const metan = PackVoice(vvm: '0.vvm', style: 2, speaker: '四国めたん', styleName: 'ノーマル');
      const ryusei = PackVoice(vvm: '15.vvm', style: 13, speaker: '青山龍星', styleName: 'ノーマル');
      await vs.speak(packPreviewRequest(cat, metan, const VoiceSelection(slot: 'm_adult', emotion: 'sultry')));
      await vs.speak(SpeakRequest('こんにちは', pack: metan, voice: const VoiceSelection(slot: 'm_adult', emotion: 'sultry')));
      await vs.speak(SpeakRequest('こんにちは', pack: ryusei, voice: const VoiceSelection(slot: 'm_adult', emotion: 'sultry')));
      // a downloaded voice IS one real style: no emotion preset (speed/pitch imitation) is ever layered on it
      expect(asked, ['四国めたん:neutral', '四国めたん:neutral', '青山龍星:neutral']);
      await vs.stop();
    });
  });
}
