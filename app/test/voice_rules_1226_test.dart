// User feedback 2026-12-26: real styles only (no speed/pitch imitation), tap the selected style to deselect,
// online caches capped, the regular voice warmed up too.
import 'dart:io';

import 'package:crimson_noir/audio/audio_cache.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/speak.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());

  group('real styles only', () {
    test('an emotion plays the speaker\'s own VOICEVOX style id; one it lacks plays the normal style', () {
      final ryusei = cat.slot('m_adult'); // 青山龍星: official adult with a real セクシー-type style
      final sultry = realStyleFor(ryusei, 'sultry');
      expect(sultry.native, isTrue);
      expect(sultry.style, isNot(ryusei.emotion('neutral').style)); // seductive ≠ normal: a different model style
      for (final s in cat.slots) {
        for (final e in s.emotions.keys) {
          final r = realStyleFor(s, e);
          expect(r.native || identical(r, s.emotion('neutral')), isTrue, reason: '${s.id}/$e');
        }
      }
    });

    test('the picker lists only real styles (+ normal), never a seductive one on a non-adult', () {
      for (final s in cat.slots) {
        final list = realStyleEmotions(s);
        expect(list.first, 'neutral');
        for (final e in list.skip(1)) {
          expect(s.emotions[e]!.native, isTrue, reason: '${s.id}/$e');
        }
      }
      expect(realStyleEmotions(cat.slot('f_teen')), isNot(contains('sultry')));
      expect(realStyleEmotions(cat.slot('m_adult')), contains('sultry'));
    });
  });

  group('tap the selected style to deselect', () {
    const normal = PackVoice(vvm: '3.vvm', style: 13, speaker: '青山龍星', styleName: 'ノーマル');
    const sexy = PackVoice(vvm: '3.vvm', style: 84, speaker: '青山龍星', styleName: 'しっとり');
    test('a non-normal style goes back to the same speaker\'s normal style', () {
      expect(deselectedPackVoice(sexy, const [normal, sexy]), normal);
    });
    test('the normal style (or a speaker without one) goes back to the regular voice', () {
      expect(deselectedPackVoice(normal, const [normal, sexy]), isNull);
      expect(deselectedPackVoice(sexy, const [sexy]), isNull);
    });
  });

  test('engine label marks a stand-in as fallback', () {
    expect(engineLabelFa('gemini', fallback: true), contains('جایگزین'));
    expect(engineLabelFa('voicevox'), isNot(contains('جایگزین')));
  });

  test('online audio caches are capped, oldest first; downloaded voices are never touched', () {
    final tmp = Directory.systemTemp.createTempSync('cn_cap');
    try {
      final dir = Directory('${tmp.path}/edge')..createSync();
      for (var i = 0; i < 30; i++) {
        final f = File('${dir.path}/${i.toRadixString(16).padLeft(40, '0')}.mp3')..writeAsBytesSync(List.filled(1000, 1));
        f.setLastModifiedSync(DateTime(2026, 1, 1).add(Duration(minutes: i)));
      }
      File('${dir.path}/keep.txt').writeAsStringSync('x');
      final n = pruneAudioDir(dir, maxFiles: 10, maxBytes: 1 << 20);
      expect(n, 20);
      final left = dir.listSync().map((e) => e.path.split('/').last).toList();
      expect(left, contains('keep.txt'));
      expect(left, contains('${29.toRadixString(16).padLeft(40, '0')}.mp3')); // newest kept
      expect(left, isNot(contains('${0.toRadixString(16).padLeft(40, '0')}.mp3')));
      final vv = Directory('${tmp.path}/voicevox')..createSync();
      File('${vv.path}/${'a' * 40}.wav').writeAsBytesSync([1]);
      expect(pruneAudioDir(vv, maxFiles: 0, maxBytes: 0), 0);
    } finally {
      tmp.deleteSync(recursive: true);
    }
  });

  test('the regular (non-downloaded) voice is warmed up too, with its real style', () async {
    SharedPreferences.setMockInitialValues({'voice.sel': '{"slot":"m_adult","emotion":"sultry","effect":"none"}'});
    final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat);
    final t = vs.warmTarget();
    expect(t, isNotNull);
    expect(t!.$2, realStyleFor(cat.slot('m_adult'), 'sultry').style);
    expect(t.$1, realStyleFor(cat.slot('m_adult'), 'sultry').vvm);
  });
}
