// Runs the on-device VOICEVOX engine in a long-lived background isolate and manages its files:
//   Open JTalk dictionary  — DOWNLOADED on demand (23.6 MB, SHA256-checked) → <app support>/voicevox/dict/
//   voice models (*.vvm)   — DOWNLOADED on demand from VOICEVOX's public voicevox_vvm release (SHA256-checked,
//                            digests in voices.json) → <app support>/voicevox/models/
// Nothing big is bundled (keeps the APK small). Only the .so files come from the APK (jniLibs/arm64-v8a),
// added by CI (build-apk.yml), which also writes assets/voicevox/engine.txt; a build without it simply
// reports the engine as unavailable.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/device_tier.dart';
import '../../core/off_main.dart';
import '../../core/platform/desktop.dart';
import '../dsp/wav.dart';
import 'voicevox_ffi.dart';
import 'world_morph.dart';
import '../../core/mode/app_side.dart';

class VoicevoxDevice {
  VoicevoxDevice._();
  static final VoicevoxDevice instance = VoicevoxDevice._();

  String? _root;
  SendPort? _port;
  Future<void>? _starting;
  String? lastError;
  int _next = 0;
  final Map<int, Completer<Object?>> _pending = {};

  /// Written by CI next to the bundled .so files.
  static const engineAsset = 'assets/voicevox/engine.txt';
  static const dictUrl = 'https://github.com/r9y9/open_jtalk/releases/download/v1.11.1/open_jtalk_dic_utf_8-1.11.tar.gz';
  static const dictSha256 = 'fe6ba0e43542cef98339abdffd903e062008ea170b04e7e2a35da805902f382a';
  static const dictSizeMb = 24;

  /// True when this build carries the engine files and the phone is arm64 Android.
  Future<bool> shipped() async {
    if (!nativeEnginesPlatform) return false;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      return m.listAssets().contains(engineAsset);
    } catch (_) {
      return false;
    }
  }

  Future<String> _rootDir() async => _root ??= await DesktopPlatform.engineDataDir('voicevox');

  Future<String> modelsDir() async {
    final d = Directory(p.join(await _rootDir(), 'models'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  /// .vvm files on the phone (all downloaded; none are bundled).
  Future<Set<String>> installedModels() async {
    final d = Directory(await modelsDir());
    return {for (final f in d.listSync().whereType<File>()) if (f.path.endsWith('.vvm')) p.basename(f.path)};
  }

  /// True once the Open JTalk dictionary has been downloaded, verified and unpacked.
  Future<bool> dictInstalled() async => File(p.join(await _rootDir(), 'dict', '.ok')).existsSync();

  /// Downloads (SHA256-checked) and unpacks the Open JTalk dictionary. [progress] gets 0..1.
  Future<void> downloadDict(void Function(double) progress) async {
    final root = await _rootDir();
    final dictDir = Directory(p.join(root, 'dict'));
    final tmp = File(p.join(root, 'open_jtalk_dic.tar.gz.part'));
    tmp.parent.createSync(recursive: true);
    await fetchVerified(dictUrl, tmp, dictSha256, (x) => progress(x * 0.9));
    // ~100 MB of gunzip + untar: on a background isolate (it froze the UI for seconds on slow phones)
    final tmpPath = tmp.path, dictPath = dictDir.path;
    await unpackDictArchiveInBackground(tmpPath, dictPath);
    await tmp.delete();
    await File(p.join(dictDir.path, '.ok')).writeAsString(dictSha256);
    progress(1);
  }

  Future<void> _unpack() async {
    if (!await dictInstalled()) throw StateError(tr('واژه‌نامه‌ی تلفظ (Open JTalk) هنوز دانلود نشده است', '発音の辞書（Open JTalk）がまだダウンロードされていません'));
  }

  String _dictDir(String root) {
    final d = Directory(p.join(root, 'dict'));
    for (final e in d.listSync().whereType<Directory>()) {
      if (File(p.join(e.path, 'sys.dic')).existsSync()) return e.path;
    }
    return d.path;
  }

  Future<void> start() => _starting ??= _start();

  /// ONNX Runtime threads for this phone: half the cores, at most 4 (8-core Galaxy A17 → 4; VOICEVOX CORE's own
  /// default is half the physical cores). The old fixed 2 left the big cores idle. Low-tier phones (DeviceTier)
  /// use 2 so the UI keeps a core.
  static int engineThreads(int cores) => (cores ~/ 2).clamp(1, 4);

  /// Sends [msg] (id first) and waits; a timeout drops the pending entry (no leak) and throws.
  Future<Object?> _call(List<Object?> msg, Duration timeout) async {
    final id = msg[0] as int;
    final c = Completer<Object?>();
    _pending[id] = c;
    _port!.send(msg);
    try {
      return await c.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  static VvResult _result(List l) {
    final w = l[0];
    final wav = w is TransferableTypedData ? w.materialize().asUint8List() : w as Uint8List;
    return VvResult(wav, [for (final m in l[1] as List) ((m as List)[0] as String, m[1] as int, m[2] as int)]);
  }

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
      await Isolate.spawn(_worker, [ready.sendPort, replies.sendPort, NativeLibs.path('voicevox_core'), NativeLibs.path('voicevox_onnxruntime'), _dictDir(root), DeviceTier.I.engineThreads, maxLoadedModels]);
      final first = await ready.first;
      if (first is String) throw StateError(first);
      _port = first as SendPort;
    } catch (e) {
      lastError = e.toString();
      _starting = null;
      rethrow;
    }
  }

  /// True once the engine isolate runs (Open JTalk + ONNX runtime loaded).
  bool get engineWarm => _port != null;

  /// Mirror of the engine isolate's model LRU (VoicevoxCore.loadModel keeps at most [maxLoadedModels] loaded and
  /// unloads the least recently used), so [modelWarm] never claims a model the engine has already dropped.
  final LinkedHashSet<String> _warmModels = LinkedHashSet();
  final Set<String> _warmStyles = {};

  /// Models kept loaded at once: 3, or 2 on low-RAM phones (DeviceTier).
  int get maxLoadedModels => DeviceTier.I.maxLoadedVoiceModels;

  void _touch(String vvm) {
    _warmModels
      ..remove(vvm)
      ..add(vvm);
    while (_warmModels.length > maxLoadedModels) {
      final old = _warmModels.first;
      _warmModels.remove(old);
      _warmStyles.removeWhere((k) => k.startsWith('$old#'));
    }
  }

  /// Memory pressure: unload all models but the most recently used one (they reload on demand).
  Future<void> trimModels({int keep = 1}) async {
    if (_port == null) return;
    try {
      await _call([_next++, 'trim', keep], const Duration(seconds: 10));
      while (_warmModels.length > keep) {
        final old = _warmModels.first;
        _warmModels.remove(old);
        _warmStyles.removeWhere((k) => k.startsWith('$old#'));
      }
    } catch (_) {}
  }

  /// True once [vvm] has been loaded into the engine (the first synthesis with it no longer pays the load).
  bool modelWarm(String vvm) => _warmModels.contains(vvm);

  /// Starts the engine and loads [vvm] in the background isolate, so the first play does not pay for it
  /// (called when a voice is chosen and at app start).
  /// With [style], one tiny synthesis also runs, so ONNX Runtime's first-run cost is paid now, not on the first tap.
  Future<void> preload(String vvm, {int? style}) async {
    if (style == null ? _warmModels.contains(vvm) : _warmStyles.contains('$vvm#$style')) return;
    await start();
    final path = p.join(await modelsDir(), vvm);
    final r = await _call([_next++, path, 'load', ?style], const Duration(seconds: 90));
    if (r is String && r != 'ok') throw VoicevoxException('load', -1, r);
    _touch(vvm);
    if (style != null) _warmStyles.add('$vvm#$style');
  }

  /// Synthesises [text] with [style] from [vvm] (a file name in the models dir).
  Future<VvResult> tts(String text, int style, String vvm, VvProsody prosody, {String? kanaText, String? expected}) async {
    await start();
    final r = await _call([_next++, p.join(await modelsDir(), vvm), text, style, prosody.speed, prosody.pitch, prosody.intonation, prosody.volume, prosody.pause, kanaText, expected],
        const Duration(seconds: 60));
    if (r is String) throw VoicevoxException('tts', -1, r);
    _touch(vvm);
    return _result(r as List);
  }

  /// Marker written by CI next to libcn_world.so (the WORLD vocoder for «ترکیب دو حالت»).
  static const worldAsset = 'assets/voicevox/world.txt';

  /// True when this build carries the WORLD library (style blend) and runs on Android.
  Future<bool> worldShipped() async {
    if (!nativeEnginesPlatform) return false;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      return m.listAssets().contains(worldAsset);
    } catch (_) {
      return false;
    }
  }

  /// A real blend of two styles of one speaker: one AudioQuery (base style, so both renditions share the
  /// timing), synthesised in both styles, then morphed with WORLD by [rate] (0 = base, 1 = second style's
  /// timbre on the base pitch). See world_morph.dart.
  Future<VvResult> ttsMix(String text, int style, String vvm, int style2, String vvm2, double rate, VvProsody prosody, {String? kanaText, String? expected}) async {
    await start();
    final dir = await modelsDir();
    final r = await _call([_next++, p.join(dir, vvm), text, style, prosody.speed, prosody.pitch, prosody.intonation, prosody.volume, prosody.pause, 'mix', p.join(dir, vvm2), style2, rate, kanaText, expected],
        const Duration(seconds: 90));
    if (r is String) throw VoicevoxException('mix', -1, r);
    _touch(vvm);
    _touch(vvm2); // same order as the engine's loads (A, then B)
    return _result(r as List);
  }

  /// The AudioQuery (Open JTalk accent phrases + the model's predicted per-mora pitch; a devoiced mora has an
  /// upper-case vowel and pitch 0) for [text] with [style] from [vvm]. Used for the pronunciation rules of
  /// «جمله‌ی خودم» — real engine data, nothing estimated.
  Future<Map<String, dynamic>> audioQuery(String text, int style, String vvm) async {
    await start();
    final r = await _call([_next++, p.join(await modelsDir(), vvm), text, style, 'aq'], const Duration(seconds: 60));
    if (r is List && r.length == 2 && r[0] == 'aq') return jsonDecode(r[1] as String) as Map<String, dynamic>;
    throw VoicevoxException('audio_query', -1, '$r');
  }

  /// Downloads a voice model from VOICEVOX's public release (progress 0..1), checked against [sha256].
  Future<void> download(String vvm, String urlTemplate, void Function(double) progress, {String? sha256}) async {
    final out = File(p.join(await modelsDir(), vvm));
    final tmp = File('${out.path}.part');
    await fetchVerified(urlTemplate.replaceAll('{vvm}', vvm), tmp, sha256, progress);
    tmp.renameSync(out.path);
  }

  /// Removes the downloaded Open JTalk dictionary (and any half-downloaded archive).
  Future<void> deleteDict() async {
    final root = await _rootDir();
    final d = Directory(p.join(root, 'dict'));
    if (d.existsSync()) d.deleteSync(recursive: true);
    final tmp = File(p.join(root, 'open_jtalk_dic.tar.gz.part'));
    if (tmp.existsSync()) tmp.deleteSync();
  }

  /// Removes a downloaded voice model (and any half-downloaded copy).
  Future<void> deleteModel(String vvm) async {
    for (final f in [File(p.join(await modelsDir(), vvm)), File(p.join(await modelsDir(), '$vvm.part'))]) {
      if (f.existsSync()) f.deleteSync();
    }
  }

  /// Streams [url] into [out]; resumes a leftover partial file with an HTTP Range request (the server may
  /// answer 200, then it starts over). Deletes the file and throws when the SHA256 does not match [expectSha].
  static Future<void> fetchVerified(String url, File out, String? expectSha, void Function(double) progress, {bool allowResume = true}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var have = allowResume && out.existsSync() ? out.lengthSync() : 0;
      final req = await client.getUrl(Uri.parse(url));
      if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final res = await req.close();
      if (res.statusCode == 416 && have > 0) {
        await res.drain<void>();
        out.deleteSync();
        client.close(force: true);
        return await fetchVerified(url, out, expectSha, progress, allowResume: false);
      }
      if (res.statusCode != 200 && res.statusCode != 206) throw HttpException('HTTP ${res.statusCode}');
      final digestOut = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestOut);
      final IOSink sink;
      if (res.statusCode == 206 && have > 0) {
        await for (final c in out.openRead()) {
          hasher.add(c);
        }
        sink = out.openWrite(mode: FileMode.append);
      } else {
        have = 0;
        sink = out.openWrite();
      }
      final total = res.contentLength > 0 ? have + res.contentLength : -1;
      var got = have;
      await for (final chunk in res) {
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        if (total > 0) progress(got / total);
      }
      await sink.close();
      hasher.close();
      if (expectSha != null && expectSha.isNotEmpty && digestOut.value.toString() != expectSha.toLowerCase()) {
        out.deleteSync();
        throw FileSystemException(tr('SHA256 فایل دانلودشده درست نیست (فایل خراب یا ناقص است)', 'ダウンロードしたファイルの SHA256 が合いません（ファイルがこわれているか、足りません）'));
      }
    } finally {
      client.close(force: true);
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

void _worker(List<Object?> args) {
  final ready = args[0] as SendPort;
  final replies = args[1] as SendPort;
  VoicevoxCore core;
  try {
    core = VoicevoxCore.open(corePath: args[2] as String, onnxruntimePath: args[3] as String, dictDir: args[4] as String, threads: args.length > 5 ? args[5] as int : 2);
    if (args.length > 6) core.maxLoaded = args[6] as int;
  } catch (e) {
    ready.send('$e');
    return;
  }
  WorldMorph? world;
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  inbox.listen((msg) {
    final m = msg as List;
    final id = m[0] as int;
    try {
      if (m.length == 3 && m[1] == 'trim') {
        core.trimTo(m[2] as int);
        replies.send([id, 'ok']);
        return;
      }
      core.loadModel(m[1] as String);
      if ((m.length == 3 || m.length == 4) && m[2] == 'load') {
        if (m.length == 4) core.tts('あ', m[3] as int); // first-run warm-up of this style's session
        replies.send([id, 'ok']);
        return;
      }
      if (m.length >= 13 && m[9] == 'mix') {
        core.loadModel(m[10] as String);
        final pr = VvProsody(speed: m[4] as double, pitch: m[5] as double, intonation: m[6] as double, volume: m[7] as double, pause: m[8] as double);
        final styleA = m[3] as int, styleB = m[11] as int;
        final q = core.guardedQuery(m[2] as String, styleA, pr, kanaText: m.length > 13 ? m[13] as String? : null, expected: m.length > 14 ? m[14] as String? : null);
        final a = decodeWav(core.synthesisQuery(q, styleA));
        final b = decodeWav(core.synthesisQuery(q, styleB));
        world ??= WorldMorph.open(NativeLibs.path('cn_world'));
        final out = world!.morph(a.samples, b.samples, a.sampleRate, m[12] as double);
        replies.send([id, [TransferableTypedData.fromList([encodeWav(Pcm(out, a.sampleRate))]), [for (final x in VoicevoxCore.moraTimings(q)) [x.$1, x.$2, x.$3]]]]);
        return;
      }
      if (m.length == 5 && m[4] == 'aq') {
        replies.send([id, ['aq', jsonEncode(core.audioQuery(m[2] as String, m[3] as int))]]);
        return;
      }
      final r = core.ttsGuarded(m[2] as String, m[3] as int,
          VvProsody(speed: m[4] as double, pitch: m[5] as double, intonation: m[6] as double, volume: m[7] as double, pause: m.length > 8 ? m[8] as double : 1),
          kanaText: m.length > 9 ? m[9] as String? : null, expected: m.length > 10 ? m[10] as String? : null);
      replies.send([id, [TransferableTypedData.fromList([r.wav]), [for (final x in r.moras) [x.$1, x.$2, x.$3]]]]);
    } catch (e) {
      replies.send([id, '$e']);
    }
  });
}

/// Unpacks the Open JTalk dictionary archive at [archivePath] (.tar.gz) into [dictPath] (replaced). Entries whose
/// path would land outside [dictPath] ("../", absolute paths) are refused: a tampered archive cannot write
/// anywhere else in the app's storage. Runs on a background isolate.
void unpackDictArchive(String archivePath, String dictPath) {
  final tar = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(File(archivePath).readAsBytesSync()));
  final dictDir = Directory(dictPath);
  if (dictDir.existsSync()) dictDir.deleteSync(recursive: true);
  final root = p.normalize(p.absolute(dictPath));
  for (final f in tar.files) {
    if (!f.isFile) continue;
    final target = safeArchivePath(root, f.name);
    if (target == null) throw FileSystemException(tr('مسیر نامعتبر در بایگانی واژه‌نامه', '辞書のアーカイブの中に正しくないパスがあります'), f.name);
    final out = File(target);
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(f.content as List<int>);
  }
}

/// [unpackDictArchive] on a background isolate. A top-level function, so the closure sent to the isolate holds
/// only the two paths (a closure made inside a VoicevoxDevice method could drag the instance along).
Future<void> unpackDictArchiveInBackground(String archivePath, String dictPath) =>
    OffMain.run(() => unpackDictArchive(archivePath, dictPath), debugName: 'cn-ojt-unpack');

/// The absolute path of archive entry [name] under [root], or null when it would escape [root].
String? safeArchivePath(String root, String name) {
  if (name.isEmpty || p.isAbsolute(name) || name.contains('\\')) return null;
  final target = p.normalize(p.join(root, name));
  return p.isWithin(root, target) ? target : null;
}
