// Persian OFFLINE voice: Piper fa_IR models run on the phone with sherpa-onnx (free, unlimited, no internet).
// Each voice is a sherpa-onnx release archive (tar.bz2, SHA256-checked). Only the model, tokens.txt and the
// Persian part of espeak-ng-data (≈1 MB of the archive's 19 MB) are kept on the phone.
// sherpa-onnx is pinned to 1.13.8: from 2.0 the library no longer contains espeak-ng (#4055), which Piper needs
// to turn Persian text into phonemes.
// Synthesis runs in one long-lived background isolate (the UI never waits on ONNX Runtime) that keeps the last
// voice loaded; the first call pays the model load (≈0.7 s on a desktop CPU, more on a phone) — [warmUp] does it early.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

import '../engines/voicevox_device.dart' show VoicevoxDevice;
import 'fa_voices.dart';
import '../../core/platform/desktop.dart';
import '../../core/mode/app_side.dart';

/// The espeak-ng-data files Piper needs for Persian (everything else in the archive is other languages).
bool keepEspeakFile(String rel) {
  const top = {'fa_dict', 'phontab', 'phonindex', 'phondata', 'phondata-manifest', 'intonations'};
  return top.contains(rel) || rel == 'lang/ira/fa' || rel == 'lang/ira/fa-Latn';
}

/// Which archive entries are kept: rel path inside the archive's top folder → destination (relative to root),
/// or null to skip. [voiceId] folders hold the model; espeak-ng-data is shared by all Persian voices.
String? piperDestFor(String entry, PiperVoice v) {
  final parts = entry.split('/');
  if (parts.length < 2) return null;
  final rel = parts.sublist(1).join('/');
  if (rel == v.model) return '${v.id}/model.onnx';
  if (rel == 'tokens.txt') return '${v.id}/tokens.txt';
  if (rel.startsWith('espeak-ng-data/')) {
    final e = rel.substring('espeak-ng-data/'.length);
    return keepEspeakFile(e) ? 'espeak-ng-data/$e' : null;
  }
  return null;
}

class PiperDevice {
  PiperDevice._();
  static final PiperDevice instance = PiperDevice._();

  /// Test seams.
  @visibleForTesting
  String? rootOverride;
  @visibleForTesting
  Future<Uint8List> Function(String text, PiperVoice v, double speed)? synthOverride;

  Future<String> root() async {
    if (rootOverride != null) return rootOverride!;
    final d = Directory(p.join((await getApplicationSupportDirectory()).path, 'piper_fa'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  Future<bool> installed(PiperVoice v) async {
    final r = await root();
    return File(p.join(r, v.id, 'model.onnx')).existsSync() &&
        File(p.join(r, v.id, 'tokens.txt')).existsSync() &&
        File(p.join(r, v.id, '.ok')).existsSync() &&
        File(p.join(r, 'espeak-ng-data', 'fa_dict')).existsSync() &&
        File(p.join(r, 'espeak-ng-data', 'phontab')).existsSync();
  }

  Future<Set<String>> installedIds() async => {
        for (final v in kPiperFaVoices)
          if (await installed(v)) v.id,
      };

  /// Downloads [v] (SHA256-checked, resumable), unpacks only what Persian needs, then deletes the archive.
  Future<void> download(PiperVoice v, void Function(double) progress) async {
    final r = await root();
    final arc = File(p.join(r, '${v.id}.tar.bz2.part'));
    await VoicevoxDevice.fetchVerified(v.url, arc, v.sha256, (x) => progress(x * 0.9));
    await unpackPiperArchiveInBackground(arc.path, r, v);
    try {
      arc.deleteSync();
    } catch (_) {}
    progress(1);
  }

  Future<void> remove(PiperVoice v) async {
    final r = await root();
    if (_loaded == v.id) await _shutdown();
    final d = Directory(p.join(r, v.id));
    if (d.existsSync()) d.deleteSync(recursive: true);
    final arc = File(p.join(r, '${v.id}.tar.bz2.part'));
    if (arc.existsSync()) arc.deleteSync();
    // the shared espeak data goes with the last voice
    if ((await installedIds()).isEmpty) {
      final e = Directory(p.join(r, 'espeak-ng-data'));
      if (e.existsSync()) e.deleteSync(recursive: true);
    }
  }

  // ---- synthesis (background isolate) ----
  SendPort? _port;
  Isolate? _iso;
  String? _loaded;
  Future<void>? _starting;

  Future<void> _start() async {
    if (_port != null) return;
    if (_starting != null) return _starting;
    final c = Completer<void>();
    _starting = c.future;
    final ready = ReceivePort();
    _iso = await Isolate.spawn(_piperWorker, ready.sendPort);
    _port = await ready.first as SendPort;
    c.complete();
    _starting = null;
  }

  Future<void> _shutdown() async {
    _iso?.kill(priority: Isolate.immediate);
    _iso = null;
    _port = null;
    _loaded = null;
  }

  /// Loads [v] now (first tap then starts at once).
  Future<void> warmUp(PiperVoice v) async {
    if (!await installed(v)) return;
    try {
      await synth('سلام', v);
    } catch (_) {}
  }

  /// 16-bit mono WAV of [text] (already normalized) in voice [v]. Throws a Persian message when not installed.
  Future<Uint8List> synth(String text, PiperVoice v, {double speed = 1.0}) async {
    if (synthOverride != null) return synthOverride!(text, v, speed);
    if (!await installed(v)) {
      throw StateError(trp('صدای آفلاین فارسی «${v.nameFa}» $onDeviceFa نیست؛ از «بسته‌های دانلودی» دانلودش کنید.', 'ペルシア語のオフラインの声「${v.nameFa}」が端末《たんまつ》にありません。「ダウンロード」から入れてください。'));
    }
    await _start();
    final r = await root();
    final reply = ReceivePort();
    _port!.send([reply.sendPort, text, p.join(r, v.id, 'model.onnx'), p.join(r, v.id, 'tokens.txt'), p.join(r, 'espeak-ng-data'), speed, v.id]);
    final res = await reply.first;
    reply.close();
    if (res is String) throw StateError('Piper: $res');
    _loaded = v.id;
    return (res as TransferableTypedData).materialize().asUint8List();
  }
}

/// Unpacks the parts of a sherpa-onnx Piper archive that Persian needs (streaming: no whole-archive copy in RAM).
void unpackPiperArchive(String archivePath, String root, PiperVoice v) {
  final tarPath = '$archivePath.tar';
  final input = InputFileStream(archivePath);
  final out = OutputFileStream(tarPath);
  try {
    BZip2Decoder().decodeStream(input, out, verify: true);
  } finally {
    input.closeSync();
    out.closeSync();
  }
  final tin = InputFileStream(tarPath);
  try {
    TarDecoder().decodeStream(tin, keepEntries: false, callback: (f) {
      if (!f.isFile) return;
      final dest = piperDestFor(f.name, v);
      if (dest == null) return;
      final file = File(p.join(root, dest));
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(f.readBytes() ?? Uint8List(0));
    });
  } finally {
    tin.closeSync();
    try {
      File(tarPath).deleteSync();
    } catch (_) {}
  }
  final model = File(p.join(root, v.id, 'model.onnx'));
  if (!model.existsSync() || model.lengthSync() < 1000000) throw StateError(tr('بستهٔ صدای ${v.nameFa} ناقص است', '${v.nameFa} の声のパックが不完全です'));
  File(p.join(root, v.id, '.ok')).writeAsStringSync(v.sha256);
}

/// 16-bit PCM WAV from float samples.
Uint8List floatToWav(Float32List s, int rate) {
  final n = s.length;
  final b = ByteData(44 + n * 2);
  void str(int o, String t) {
    for (var i = 0; i < t.length; i++) {
      b.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setInt16(44 + i * 2, (s[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

void _piperWorker(SendPort ready) {
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  so.OfflineTts? tts;
  String? loaded;
  var bound = false;
  inbox.listen((msg) {
    final m = msg as List;
    final reply = m[0] as SendPort;
    try {
      if (!bound) {
        so.initBindings();
        bound = true;
      }
      final id = m[6] as String;
      if (tts == null || loaded != id) {
        tts?.free();
        tts = so.OfflineTts(so.OfflineTtsConfig(
          model: so.OfflineTtsModelConfig(
            vits: so.OfflineTtsVitsModelConfig(model: m[2] as String, tokens: m[3] as String, dataDir: m[4] as String),
            numThreads: Platform.numberOfProcessors >= 4 ? 2 : 1,
            debug: false,
          ),
          maxNumSenetences: 1,
        ));
        loaded = id;
      }
      final a = tts!.generate(text: m[1] as String, sid: 0, speed: m[5] as double);
      if (a.samples.isEmpty) throw StateError('no audio');
      reply.send(TransferableTypedData.fromList([floatToWav(a.samples, a.sampleRate)]));
    } catch (e) {
      reply.send('$e');
    }
  });
}

/// [unpackPiperArchive] on a background isolate. Top-level so the closure holds only the paths and the voice
/// (inside [PiperDevice.download] its context also holds the UI's progress callback, which cannot be sent).
Future<void> unpackPiperArchiveInBackground(String archivePath, String root, PiperVoice v) =>
    Isolate.run(() => unpackPiperArchive(archivePath, root, v));
