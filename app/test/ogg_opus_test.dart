// Ogg Opus → WAV (lib/audio/dsp/ogg_opus.dart), which the Windows build uses for the bundled clips.
// Runs against the system libopus (Linux) or CN_OPUS_LIB; skipped when neither is there.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crimson_noir/audio/dsp/ogg_opus.dart';
import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:flutter_test/flutter_test.dart';

String? _lib() {
  final env = Platform.environment['CN_OPUS_LIB'];
  for (final c in [?env, Platform.isWindows ? 'opus.dll' : 'libopus.so.0']) {
    try {
      DynamicLibrary.open(c);
      return c;
    } catch (_) {}
  }
  return null;
}

void main() {
  test('parses the Ogg pages of a bundled clip (no library needed)', () {
    final s = OggOpusStream.parse(File('assets/audio/kana/k_3042.ogg').readAsBytesSync());
    expect(s.channels, 1);
    expect(s.preSkip, greaterThan(0));
    expect(s.packets, isNotEmpty);
    expect(s.lastGranule, greaterThan(s.preSkip));
  });

  test('rejects a file that is not Ogg', () {
    expect(() => OggOpusStream.parse(File('assets/brand/logo.png').readAsBytesSync()), throwsA(isA<OggOpusException>()));
  });

  final lib = _lib();
  test('decodes bundled clips to WAV with the length the clip index gives', () {
    final dec = OggOpusDecoder.open(lib);
    final idx = jsonDecode(File('assets/audio/index_kana.json').readAsStringSync()) as Map<String, dynamic>;
    var n = 0;
    for (final e in idx.values.take(12)) {
      final m = e as Map<String, dynamic>;
      final ogg = File('assets/audio/${m['file']}').readAsBytesSync();
      final pcm = decodeWav(dec.toWav(ogg));
      expect(pcm.sampleRate, 48000);
      final ms = pcm.seconds * 1000;
      expect((ms - (m['ms'] as num)).abs(), lessThan(40), reason: '${m['file']}: $ms ms vs ${m['ms']}');
      expect(rms(pcm.samples), greaterThan(0.005), reason: 'not silent');
      n++;
    }
    expect(n, 12);
  }, skip: lib == null ? 'no libopus here' : false);
}
