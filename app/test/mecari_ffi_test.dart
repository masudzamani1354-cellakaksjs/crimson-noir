// The dart:ffi binding against a real libmecari_capi (same C ABI as the Android build) and the real model.
// Runs only when both are given, e.g. the Linux library from the pymecari 0.4.0 wheel:
//   MECARI_TEST_LIB=…/site-packages/pymecari/_lib/libmecari_capi.so \
//   MECARI_TEST_MODEL=…/mecari_readings_pitch.bin flutter test test/mecari_ffi_test.dart
import 'dart:io';

import 'package:crimson_noir/features/readings/mecari/mecari_ffi.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lib = Platform.environment['MECARI_TEST_LIB'];
  final model = Platform.environment['MECARI_TEST_MODEL'];
  final skip = lib == null || model == null ? 'set MECARI_TEST_LIB and MECARI_TEST_MODEL' : false;

  test('real engine: 橋 vs 箸, 東京, readings + memory-mapped model', () {
    final ffi = MecariFfi.open(lib!);
    expect(ffi.abiVersion, 1);
    final e = ffi.load(model!);
    final info = e.info();
    expect(info['has_pitch_accent'], isTrue);
    expect(info['pron_type'], 'readings');
    MecariAnalysis run(String t) => MecariAnalysis.fromCapiJson(t, e.analyzeJson(t));

    final hashi = run('橋を渡る。');
    expect(hashi.tokens.first.reading, 'はし');
    expect(hashi.phrases.first.nucleus, 2);
    final chopsticks = run('箸で食べる。');
    expect(chopsticks.phrases.first.nucleus, 1);
    final tokyo = run('東京に行きました。');
    expect(tokyo.tokens.first.reading, 'とうきょう');
    expect(tokyo.phrases.first.nucleus, 0);
    final wa = run('私は学生です。');
    expect(wa.tokens[1].reading, 'は'); // traditional reading, not わ
    e.dispose();
    expect(e.isOpen, isFalse);
  }, skip: skip);
}
