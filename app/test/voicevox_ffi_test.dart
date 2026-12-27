// On-device VOICEVOX binding (lib/audio/engines/voicevox_ffi.dart) against the real C API.
// The Android build uses the same calls with the Android .so files; here it runs against the Linux arm64
// C API of the same release (0.17.1). Skipped unless CN_VV_CORE points at libvoicevox_core.so:
//   CN_VV_CORE=/workspace/tools/vv_linux_capi/c_api/lib/libvoicevox_core.so \
//   CN_VV_ORT=/workspace/tools/voicevox/voicevox_core/onnxruntime/lib/libvoicevox_onnxruntime.so.1.17.3 \
//   CN_VV_DICT=/workspace/tools/voicevox/voicevox_core/dict/open_jtalk_dic_utf_8-1.11 \
//   CN_VV_VVM=/workspace/tools/voicevox/voicevox_core/models/vvms/0.vvm flutter test test/voicevox_ffi_test.dart
import 'dart:io';

import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final core = env['CN_VV_CORE'];
  test('VOICEVOX C API: any sentence → WAV + mora timings', () {
    final vv = VoicevoxCore.open(corePath: core!, onnxruntimePath: env['CN_VV_ORT']!, dictDir: env['CN_VV_DICT']!);
    expect(vv.version, startsWith('0.17'));
    vv.loadModel(env['CN_VV_VVM']!);
    final r = vv.tts('今日はとてもいい天気ですね。', 2, const VvProsody(speed: 1.1, pitch: 0.02));
    final pcm = decodeWav(r.wav);
    expect(pcm.sampleRate, 24000);
    expect(pcm.seconds, greaterThan(1.0));
    expect(rms(pcm.samples), greaterThan(0.01));
    expect(r.moras.length, greaterThanOrEqualTo(14)); // きょ う は と て も い い て ん き で す ね
    expect(r.moras.last.$3, lessThanOrEqualTo((pcm.seconds * 1000).round()));
    // the user's own sentence, rude register, another style of the same model
    final r2 = vv.tts('ふざけんな、このクソ野郎！', 6);
    expect(decodeWav(r2.wav).seconds, greaterThan(0.8));
    File('${Directory.systemTemp.path}/vv_ffi_test.wav').writeAsBytesSync(r.wav);
  }, skip: core == null ? 'set CN_VV_CORE to run against the real VOICEVOX C API' : null, timeout: const Timeout(Duration(minutes: 3)));

  test('mora timings formula', () {
    final q = {
      'speedScale': 2.0,
      'prePhonemeLength': 0.1,
      'accent_phrases': [
        {
          'moras': [
            {'text': 'コ', 'consonant_length': 0.1, 'vowel_length': 0.1},
            {'text': 'ン', 'consonant_length': null, 'vowel_length': 0.2},
          ],
          'pause_mora': {'text': '、', 'vowel_length': 0.4},
        },
        {
          'moras': [
            {'text': 'ニ', 'consonant_length': 0.06, 'vowel_length': 0.14},
          ],
          'pause_mora': null,
        },
      ],
    };
    final m = VoicevoxCore.moraTimings(q);
    expect(m, [('コ', 50, 150), ('ン', 150, 250), ('ニ', 450, 550)]);
  });
}
