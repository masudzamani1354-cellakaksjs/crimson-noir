// Ogg Opus → PCM through libopus (dart:ffi). Used on Windows, where Media Foundation cannot be relied on to
// open .ogg/Opus files (the bundled clips are Ogg Opus): the clip is decoded here and played as a WAV.
// Android and Linux (GStreamer) play the .ogg files directly and never load this.
//
// Library: opus.dll next to the .exe on Windows (built from the official libopus release in CI,
// .github/workflows/build-desktop.yml); libopus.so.0 from the system on Linux (only used by the tests).
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'wav.dart';

typedef _CreateN = Pointer<Void> Function(Int32, Int32, Pointer<Int32>);
typedef _CreateD = Pointer<Void> Function(int, int, Pointer<Int32>);
typedef _DecodeN = Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32, Pointer<Float>, Int32, Int32);
typedef _DecodeD = int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Float>, int, int);
typedef _DestroyN = Void Function(Pointer<Void>);
typedef _DestroyD = void Function(Pointer<Void>);

class OggOpusException implements Exception {
  OggOpusException(this.message);
  final String message;
  @override
  String toString() => 'Ogg Opus: $message';
}

/// The Opus packets of the first logical stream of an Ogg file, plus its head fields.
class OggOpusStream {
  OggOpusStream(this.channels, this.preSkip, this.packets, this.lastGranule);
  final int channels;
  final int preSkip;
  final List<Uint8List> packets;
  final int lastGranule;

  static OggOpusStream parse(Uint8List b) {
    final packets = <Uint8List>[];
    var cur = BytesBuilder(copy: false);
    var pos = 0;
    int? serial;
    var lastGranule = -1;
    while (pos + 27 <= b.length) {
      if (b[pos] != 0x4F || b[pos + 1] != 0x67 || b[pos + 2] != 0x67 || b[pos + 3] != 0x53) {
        throw OggOpusException('bad page at $pos');
      }
      final bd = ByteData.sublistView(b, pos);
      final granule = bd.getInt64(6, Endian.little);
      final s = bd.getUint32(14, Endian.little);
      final nseg = b[pos + 26];
      var data = pos + 27 + nseg;
      if (data > b.length) throw OggOpusException('truncated page');
      final mine = serial == null || serial == s;
      serial ??= s;
      for (var i = 0; i < nseg; i++) {
        final len = b[pos + 27 + i];
        if (data + len > b.length) throw OggOpusException('truncated segment');
        if (mine) {
          cur.add(Uint8List.sublistView(b, data, data + len));
          if (len < 255) {
            packets.add(cur.takeBytes());
            cur = BytesBuilder(copy: false);
          }
        }
        data += len;
      }
      if (mine && granule >= 0) lastGranule = granule;
      pos = data;
    }
    if (packets.length < 2) throw OggOpusException('no audio packets');
    final head = packets[0];
    if (head.length < 19 || String.fromCharCodes(head.sublist(0, 8)) != 'OpusHead') throw OggOpusException('not Opus');
    final hd = ByteData.sublistView(head);
    final channels = head[9];
    final preSkip = hd.getUint16(10, Endian.little);
    if (head[18] != 0 && channels > 2) throw OggOpusException('multichannel mapping $channels');
    // packets[1] is OpusTags
    return OggOpusStream(channels, preSkip, packets.sublist(2), lastGranule);
  }
}

class OggOpusDecoder {
  OggOpusDecoder._(DynamicLibrary lib)
      : _create = lib.lookupFunction<_CreateN, _CreateD>('opus_decoder_create'),
        _decode = lib.lookupFunction<_DecodeN, _DecodeD>('opus_decode_float'),
        _destroy = lib.lookupFunction<_DestroyN, _DestroyD>('opus_decoder_destroy');

  final _CreateD _create;
  final _DecodeD _decode;
  final _DestroyD _destroy;

  static OggOpusDecoder? _instance;

  /// Opens libopus ([path] overrides the platform default).
  static OggOpusDecoder open([String? path]) =>
      _instance ??= OggOpusDecoder._(DynamicLibrary.open(path ?? (Platform.isWindows ? 'opus.dll' : 'libopus.so.0')));

  /// Decodes a whole Ogg Opus file to mono 48 kHz PCM (pre-skip removed, trimmed to the final granule position).
  Pcm decode(Uint8List ogg) {
    final s = OggOpusStream.parse(ogg);
    const rate = 48000;
    const maxFrame = 5760; // 120 ms at 48 kHz
    final ch = s.channels.clamp(1, 2);
    return using((arena) {
      final err = arena<Int32>();
      final dec = _create(rate, ch, err);
      if (dec == nullptr || err.value != 0) throw OggOpusException('decoder_create ${err.value}');
      try {
        final pcm = arena<Float>(maxFrame * ch);
        var inBuf = arena<Uint8>(4096);
        var inCap = 4096;
        final out = <double>[];
        for (final pkt in s.packets) {
          if (pkt.isEmpty) continue;
          if (pkt.length > inCap) {
            inCap = pkt.length;
            inBuf = arena<Uint8>(inCap);
          }
          inBuf.asTypedList(pkt.length).setAll(0, pkt);
          final n = _decode(dec, inBuf, pkt.length, pcm, maxFrame, 0);
          if (n < 0) throw OggOpusException('decode $n');
          final f = pcm.asTypedList(n * ch);
          if (ch == 1) {
            out.addAll(f);
          } else {
            for (var i = 0; i < n; i++) {
              out.add((f[2 * i] + f[2 * i + 1]) / 2);
            }
          }
        }
        var start = s.preSkip.clamp(0, out.length);
        var end = out.length;
        if (s.lastGranule > 0) end = (s.lastGranule).clamp(start, out.length);
        return Pcm(Float32List.fromList(out.sublist(start, end)), rate);
      } finally {
        _destroy(dec);
      }
    });
  }

  /// [decode], as a 16-bit WAV file's bytes.
  Uint8List toWav(Uint8List ogg) => encodeWav(decode(ogg));
}
