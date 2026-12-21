// Minimal PCM WAV codec (pure Dart, no Flutter imports, so tool/render_fx.dart can use it too).
import 'dart:math' as math;
import 'dart:typed_data';

class Pcm {
  Pcm(this.samples, this.sampleRate);

  /// Mono samples in [-1, 1].
  final Float32List samples;
  final int sampleRate;

  double get seconds => samples.length / sampleRate;
}

/// Decodes 16-bit (or 8/24/32-bit int, 32-bit float) PCM WAV; stereo is mixed down to mono.
Pcm decodeWav(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  if (bytes.length < 12 || String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' || String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
    throw const FormatException('not a WAV file');
  }
  var pos = 12;
  int channels = 1, rate = 24000, bits = 16, format = 1;
  Uint8List? data;
  while (pos + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
    var size = bd.getUint32(pos + 4, Endian.little);
    final start = pos + 8;
    if (start + size > bytes.length) size = bytes.length - start; // streamed WAVs may carry a bogus size
    if (id == 'fmt ') {
      format = bd.getUint16(start, Endian.little);
      channels = bd.getUint16(start + 2, Endian.little);
      rate = bd.getUint32(start + 4, Endian.little);
      bits = bd.getUint16(start + 14, Endian.little);
      if (format == 0xFFFE && size >= 26) format = bd.getUint16(start + 24, Endian.little);
    } else if (id == 'data') {
      data = Uint8List.sublistView(bytes, start, start + size);
    }
    pos = start + size + (size & 1);
  }
  if (data == null) throw const FormatException('WAV without data chunk');
  return Pcm(_toFloat(data, channels, bits, format), rate);
}

/// Raw little-endian 16-bit mono PCM (Gemini TTS returns audio/L16;rate=24000).
Pcm decodeL16(Uint8List raw, int rate) => Pcm(_toFloat(raw, 1, 16, 1), rate);

Float32List _toFloat(Uint8List data, int channels, int bits, int format) {
  final bd = ByteData.sublistView(data);
  final bps = bits ~/ 8;
  final frames = data.length ~/ (bps * channels);
  final out = Float32List(frames);
  for (var f = 0; f < frames; f++) {
    var acc = 0.0;
    for (var c = 0; c < channels; c++) {
      final o = (f * channels + c) * bps;
      double v;
      if (format == 3 && bits == 32) {
        v = bd.getFloat32(o, Endian.little);
      } else if (bits == 16) {
        v = bd.getInt16(o, Endian.little) / 32768.0;
      } else if (bits == 8) {
        v = (data[o] - 128) / 128.0;
      } else if (bits == 24) {
        var x = data[o] | (data[o + 1] << 8) | (data[o + 2] << 16);
        if (x & 0x800000 != 0) x -= 0x1000000;
        v = x / 8388608.0;
      } else {
        v = bd.getInt32(o, Endian.little) / 2147483648.0;
      }
      acc += v;
    }
    out[f] = acc / channels;
  }
  return out;
}

/// Encodes mono 16-bit PCM WAV.
Uint8List encodeWav(Pcm pcm) {
  final n = pcm.samples.length;
  final b = ByteData(44 + n * 2);
  void s(int o, String t) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  s(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  s(8, 'WAVE');
  s(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, pcm.sampleRate, Endian.little);
  b.setUint32(28, pcm.sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  s(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    final v = (pcm.samples[i].clamp(-1.0, 1.0) * 32767).round();
    b.setInt16(44 + i * 2, v, Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Peak in dBFS (for tests).
double peakDb(Float32List x) {
  var p = 0.0;
  for (final v in x) {
    p = math.max(p, v.abs());
  }
  return p == 0 ? -120 : 20 * math.log(p) / math.ln10;
}

double rms(Float32List x) {
  if (x.isEmpty) return 0;
  var s = 0.0;
  for (final v in x) {
    s += v * v;
  }
  return math.sqrt(s / x.length);
}
