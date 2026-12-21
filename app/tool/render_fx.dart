// Sandbox tool: applies a Crimson Noir voice effect (lib/audio/dsp) to a WAV.
//   dart run tool/render_fx.dart <effect|emotion:ID> in.wav out.wav
// Same code as the app, so pre-rendered fantasy dialogue clips sound exactly like on-device effects.
import 'dart:io';

import '../lib/audio/dsp/effects.dart';
import '../lib/audio/dsp/wav.dart';

void main(List<String> a) {
  if (a.length == 1 && a[0] == '--list') {
    for (final e in kVoiceEffects) {
      stdout.writeln('${e.id}\t${e.group}\t${e.fa}');
    }
    return;
  }
  // batch mode: lines "effect<TAB>in<TAB>out" on stdin
  if (a.isEmpty) {
    for (final line in stdin.readLineSync() == null ? <String>[] : <String>[]) {
      stdout.writeln(line);
    }
  }
  final pcm = decodeWav(File(a[1]).readAsBytesSync());
  final id = a[0];
  final y = id.startsWith('emotion:') ? emotionFx(id.substring(8), pcm.samples, pcm.sampleRate) : effectById(id)!.run(pcm.samples, pcm.sampleRate);
  File(a[2]).writeAsBytesSync(encodeWav(Pcm(y, pcm.sampleRate)));
}
