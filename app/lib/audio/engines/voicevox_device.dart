// Runs the on-device VOICEVOX engine in a long-lived background isolate and manages its files:
//   assets/voicevox/open_jtalk_dic.tar.gz  → <app support>/voicevox/dict/open_jtalk_dic_utf_8-1.11
//   assets/voicevox/models/*.vvm           → <app support>/voicevox/models/   (bundled: 0.vvm, 15.vvm)
//   downloaded models (VOICEVOX's public voicevox_vvm release) go to the same folder.
// The .so files come from the APK (jniLibs/arm64-v8a). All of it is added by CI (build-apk.yml); a build
// without them simply reports the engine as unavailable.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'voicevox_ffi.dart';

class VoicevoxDevice {
  VoicevoxDevice._();
  static final VoicevoxDevice instance = VoicevoxDevice._();

  String? _root;
  SendPort? _port;
  Future<void>? _starting;
  String? lastError;
  int _next = 0;
  final Map<int, Completer<Object?>> _pending = {};

  static const dictAsset = 'assets/voicevox/open_jtalk_dic.tar.gz';

  /// True when this build carries the engine files and the phone is arm64 Android.
  Future<bool> shipped() async {
    if (!Platform.isAndroid) return false;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      return m.listAssets().contains(dictAsset);
    } catch (_) {
      return false;
    }
  }

  Future<String> _rootDir() async => _root ??= p.join((await getApplicationSupportDirectory()).path, 'voicevox');

  Future<String> modelsDir() async {
    final d = Directory(p.join(await _rootDir(), 'models'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  /// .vvm files on the phone (bundled ones are unpacked on first use).
  Future<Set<String>> installedModels() async {
    final d = Directory(await modelsDir());
    return {for (final f in d.listSync().whereType<File>()) if (f.path.endsWith('.vvm')) p.basename(f.path)};
  }

  Future<void> _unpack() async {
    final root = await _rootDir();
    final dictDir = Directory(p.join(root, 'dict'));
    final marker = File(p.join(dictDir.path, '.ok'));
    if (!marker.existsSync()) {
      final data = await rootBundle.load(dictAsset);
      final tar = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(data.buffer.asUint8List()));
      for (final f in tar.files) {
        if (!f.isFile) continue;
        final out = File(p.join(dictDir.path, f.name));
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(f.content as List<int>);
      }
      marker.writeAsStringSync('1');
    }
    final models = await modelsDir();
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final a in manifest.listAssets().where((a) => a.startsWith('assets/voicevox/models/') && a.endsWith('.vvm'))) {
      final out = File(p.join(models, p.basename(a)));
      if (out.existsSync()) continue;
      final data = await rootBundle.load(a);
      final tmp = File('${out.path}.part');
      tmp.writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      tmp.renameSync(out.path);
    }
  }

  String _dictDir(String root) {
    final d = Directory(p.join(root, 'dict'));
    for (final e in d.listSync().whereType<Directory>()) {
      if (File(p.join(e.path, 'sys.dic')).existsSync()) return e.path;
    }
    return d.path;
  }

  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    try {
      await _unpack();
      final root = await _rootDir();
      final ready = ReceivePort();
      final replies = ReceivePort();
      replies.listen((msg) {
        final m = msg as List;
        _pending.remove(m[0] as int)?.complete(m[1]);
      });
      await Isolate.spawn(_worker, [ready.sendPort, replies.sendPort, 'libvoicevox_core.so', 'libvoicevox_onnxruntime.so', _dictDir(root)]);
      final first = await ready.first;
      if (first is String) throw StateError(first);
      _port = first as SendPort;
    } catch (e) {
      lastError = e.toString();
      _starting = null;
      rethrow;
    }
  }

  /// Synthesises [text] with [style] from [vvm] (a file name in the models dir).
  Future<VvResult> tts(String text, int style, String vvm, VvProsody prosody) async {
    await start();
    final id = _next++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _port!.send([id, p.join(await modelsDir(), vvm), text, style, prosody.speed, prosody.pitch, prosody.intonation, prosody.volume]);
    final r = await c.future.timeout(const Duration(seconds: 60));
    if (r is String) throw VoicevoxException('tts', -1, r);
    final l = r as List;
    return VvResult(l[0] as Uint8List, [for (final m in l[1] as List) ((m as List)[0] as String, m[1] as int, m[2] as int)]);
  }

  /// Downloads a voice model from VOICEVOX's public release (progress 0..1).
  Future<void> download(String vvm, String urlTemplate, void Function(double) progress) async {
    final out = File(p.join(await modelsDir(), vvm));
    final tmp = File('${out.path}.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(urlTemplate.replaceAll('{vvm}', vvm)));
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength;
      var got = 0;
      final sink = tmp.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress(got / total);
      }
      await sink.close();
      tmp.renameSync(out.path);
    } finally {
      client.close(force: true);
    }
  }
}

void _worker(List<Object?> args) {
  final ready = args[0] as SendPort;
  final replies = args[1] as SendPort;
  VoicevoxCore core;
  try {
    core = VoicevoxCore.open(corePath: args[2] as String, onnxruntimePath: args[3] as String, dictDir: args[4] as String);
  } catch (e) {
    ready.send('$e');
    return;
  }
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  inbox.listen((msg) {
    final m = msg as List;
    final id = m[0] as int;
    try {
      core.loadModel(m[1] as String);
      final r = core.tts(m[2] as String, m[3] as int,
          VvProsody(speed: m[4] as double, pitch: m[5] as double, intonation: m[6] as double, volume: m[7] as double));
      replies.send([id, [r.wav, [for (final x in r.moras) [x.$1, x.$2, x.$3]]]]);
    } catch (e) {
      replies.send([id, '$e']);
    }
  });
}
