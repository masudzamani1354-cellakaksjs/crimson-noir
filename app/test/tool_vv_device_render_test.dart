// Data tool (skipped normally): renders sentences through the ON-DEVICE VOICEVOX path (the same dart:ffi
// binding the APK uses, here against the Linux arm64 C API of the same release) for the voices bundled in the
// APK (0.vvm, 15.vvm), so data/voice/voice_qa.py can transcribe them. Needs the CN_VV_* variables of
// voicevox_ffi_test.dart plus CN_VV_VVM2 (15.vvm) and CN_VV_OUT (output dir); writes <out>/list.json.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  test('render on-device VOICEVOX clips', () {
    final out = Directory(env['CN_VV_OUT']!)..createSync(recursive: true);
    final vv = VoicevoxCore.open(corePath: env['CN_VV_CORE']!, onnxruntimePath: env['CN_VV_ORT']!, dictDir: env['CN_VV_DICT']!);
    vv.loadModel(env['CN_VV_VVM']!);
    vv.loadModel(env['CN_VV_VVM2']!);
    final voices = jsonDecode(File('assets/voice/voices.json').readAsStringSync()) as Map<String, dynamic>;
    const lines = [
      ('すみません、駅はどこですか。', 'すみませんえきはどこですか'),
      ('この電車は東京に行きますか。', 'このでんしゃはとうきょうにいきますか'),
      ('三時十五分に会いましょう。', 'さんじじゅうごふんにあいましょう'),
      ('ふざけんな、何回言わせるんだよ！', 'ふざけんななんかいいわせるんだよ'),
    ];
    final list = <Map<String, dynamic>>[];
    for (final slot in (voices['slots'] as List).cast<Map<String, dynamic>>()) {
      final emos = (slot['emotions'] as Map).cast<String, dynamic>();
      for (final emo in ['neutral', 'happy', 'angry', 'whisper', 'scared']) {
        final e = (emos[emo] ?? emos['neutral']) as Map<String, dynamic>;
        if (!['0.vvm', '15.vvm'].contains(e['vvm'])) continue;
        for (var i = 0; i < lines.length; i++) {
          if (emo != 'neutral' && i > 1) continue;
          final p = VvProsody(speed: (e['speed'] as num).toDouble(), pitch: (e['pitch'] as num).toDouble(), intonation: (e['intonation'] as num).toDouble(), volume: (e['volume'] as num).toDouble());
          final r = vv.tts(lines[i].$1, e['style'] as int, p);
          final id = 'vvdev.${slot['id']}.$emo.$i';
          final f = File('${out.path}/$id.wav')..writeAsBytesSync(r.wav);
          list.add({'id': id, 'set': 'on-device', 'path': f.path, 'kana': lines[i].$2, 'slot': slot['id'], 'emotion': emo, 'effect': null});
        }
      }
    }
    File('${out.path}/list.json').writeAsStringSync(jsonEncode(list));
    expect(list, isNotEmpty);
  }, skip: env['CN_VV_OUT'] == null ? 'data tool: set CN_VV_OUT and the CN_VV_* paths' : null, timeout: const Timeout(Duration(minutes: 10)));
}
