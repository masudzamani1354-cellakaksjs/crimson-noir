// On-device Google Mecari for free text (translator results, «جمله‌ی خودم»):
//   engine  — libmecari_capi.so in the APK (arm64-v8a, built by CI; marker assets/mecari/engine.txt)
//   model   — mecari_readings_pitch.bin (official release models-20261223, 29.9 MB), DOWNLOADED on demand from
//             github.com/google/mecari/releases, SHA-256-checked, into <app support>/mecari/models/ (its own
//             folder; the VOICEVOX folder is never touched). Listed in «بسته‌های دانلودی».
// The readings_pitch model gives both the furigana reading (traditional style: は stays は) and the pitch accent.
// On the 7,097 bundled sentences its readings matched the readings-only model on every sentence, so one model
// is downloaded instead of two (see tools/mecari/precompute.py).
// Analysis runs in a long-lived background isolate; results are cached in memory.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../audio/engines/voicevox_device.dart' show VoicevoxDevice;
import '../../../core/off_main.dart';
import '../../../core/platform/desktop.dart';
import 'mecari_ffi.dart';
import 'mecari_models.dart';
import 'mecari_static.dart';

/// The model this app downloads.
class MecariModelFile {
  static const name = 'mecari_readings_pitch.bin';
  static const release = 'models-20261223';
  static const url = 'https://github.com/google/mecari/releases/download/$release/$name';
  static const bytes = 29896240;
  static const sha256 = 'dd09fba8916d40eff1c0690c7c7e76ed352d993841f28f48bd176e2d527f61ea';
}

/// Where the model lives on the phone.
class MecariModelStore {
  MecariModelStore({Future<Directory> Function()? supportDir}) : _supportDir = supportDir ?? getApplicationSupportDirectory;
  final Future<Directory> Function() _supportDir;

  /// Own subfolder of the app-support dir (VOICEVOX uses support/voicevox; this never goes there).
  static const folder = 'mecari';

  Future<String> modelsDir() async {
    final d = Directory(p.join((await _supportDir()).path, folder, 'models'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d.path;
  }

  Future<String> modelPath() async => p.join(await modelsDir(), MecariModelFile.name);

  /// Installed = the file is there with the expected size (its SHA-256 was checked when it was downloaded).
  Future<bool> installed() async {
    final f = File(await modelPath());
    return f.existsSync() && f.lengthSync() == MecariModelFile.bytes;
  }

  /// Downloads into a .part file (resumable), checks SHA-256, then renames into place.
  Future<void> download(void Function(double) progress, {Future<void> Function(String url, File out, String sha, void Function(double) progress)? fetch}) async {
    final out = File(await modelPath());
    final tmp = File('${out.path}.part');
    await (fetch ?? VoicevoxDevice.fetchVerified)(MecariModelFile.url, tmp, MecariModelFile.sha256, progress);
    tmp.renameSync(out.path);
    MecariDevice.instance.reset();
  }

  Future<void> remove() async {
    MecariDevice.instance.reset();
    final path = await modelPath();
    for (final f in [File(path), File('$path.part')]) {
      if (f.existsSync()) f.deleteSync();
    }
  }
}

/// Why free-text readings are not available right now (null = available).
enum MecariUnavailable { notShipped, noModel, failed }

/// Engine seam (tests inject a fake): analyze returns the C ABI JSON.
abstract class MecariEngineRunner {
  Future<String> analyzeJson(String text);
  Future<void> close();
}

/// Runs the real engine in a background isolate.
class _IsolateRunner implements MecariEngineRunner {
  _IsolateRunner._(this._port, this._replies);
  final SendPort _port;
  final ReceivePort _replies;
  final Map<int, Completer<Object?>> _pending = {};
  int _next = 0;

  static Future<_IsolateRunner> start(String libPath, String modelPath) async {
    final ready = ReceivePort();
    final replies = ReceivePort();
    await Isolate.spawn(_mecariWorker, [ready.sendPort, replies.sendPort, libPath, modelPath]);
    final first = await ready.first;
    if (first is String) {
      replies.close();
      throw MecariException('start', -1, first);
    }
    final r = _IsolateRunner._(first as SendPort, replies);
    replies.listen((m) {
      final l = m as List;
      r._pending.remove(l[0] as int)?.complete(l[1]);
    });
    return r;
  }

  @override
  Future<String> analyzeJson(String text) async {
    final id = _next++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _port.send([id, text]);
    final r = await c.future.timeout(const Duration(seconds: 20));
    if (r is List && r.length == 2 && r[0] == 'ok') return r[1] as String;
    throw MecariException('analyze', -1, '$r');
  }

  @override
  Future<void> close() async {
    _port.send(null);
    _replies.close();
  }
}

void _mecariWorker(List<Object?> args) {
  final ready = args[0] as SendPort;
  final replies = args[1] as SendPort;
  MecariEngine engine;
  try {
    engine = MecariFfi.open(args[2] as String).load(args[3] as String);
    final info = engine.info();
    if (info['has_pitch_accent'] != true || info['pron_type'] != 'readings') {
      ready.send('unexpected model: $info');
      return;
    }
  } catch (e) {
    ready.send('$e');
    return;
  }
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  inbox.listen((msg) {
    if (msg == null) {
      engine.dispose();
      inbox.close();
      return;
    }
    final m = msg as List;
    try {
      replies.send([m[0], ['ok', engine.analyzeJson(m[1] as String)]]);
    } catch (e) {
      replies.send([m[0], '$e']);
    }
  });
}

class MecariDevice {
  MecariDevice({MecariModelStore? store, this.shippedCheck, this.runnerFactory}) : store = store ?? MecariModelStore();

  static MecariDevice instance = MecariDevice();

  /// Written by CI next to libmecari_capi.so (build-apk.yml).
  static const engineAsset = 'assets/mecari/engine.txt';

  final MecariModelStore store;
  final Future<bool> Function()? shippedCheck;
  final Future<MecariEngineRunner> Function(String modelPath)? runnerFactory;

  Future<MecariEngineRunner>? _runner;
  String? lastError;
  final LinkedHashMap<String, MecariAnalysis> _cache = LinkedHashMap();
  static const _cacheMax = 400;

  /// Bumped when availability changes (model downloaded / removed).
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// True when this build carries the engine and runs on Android.
  Future<bool> shipped() async {
    if (shippedCheck != null) return shippedCheck!();
    if (!nativeEnginesPlatform) return false;
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      return m.listAssets().contains(engineAsset);
    } catch (_) {
      return false;
    }
  }

  Future<MecariUnavailable?> unavailable() async {
    if (!await shipped()) return MecariUnavailable.notShipped;
    if (!await store.installed()) return MecariUnavailable.noModel;
    if (lastError != null && _runner == null) return MecariUnavailable.failed;
    return null;
  }

  /// Drops the running engine (after a model download or removal).
  void reset() {
    final r = _runner;
    _runner = null;
    lastError = null;
    _cache.clear();
    if (r != null) unawaited(r.then((x) => x.close()).catchError((Object _) {}));
    revision.value++;
  }

  Future<MecariEngineRunner> _start() => _runner ??= () async {
        try {
          final path = await store.modelPath();
          return await (runnerFactory ?? (m) async => _IsolateRunner.start(NativeLibs.path('mecari_capi'), m))(path);
        } catch (e) {
          lastError = '$e';
          _runner = null;
          rethrow;
        }
      }();

  /// Readings + pitch of [text] from the on-device engine; null when it is not available or failed.
  Future<MecariAnalysis?> analyze(String text) async {
    final t = text;
    if (t.trim().isEmpty) return null;
    final hit = _cache.remove(t);
    if (hit != null) return _cache[t] = hit;
    if (await unavailable() != null) return null;
    // the same line asked by several widgets at once (romaji line, karaoke, pitch view) → one engine call
    return _inFlight(t, () async {
      try {
        final json = await (await _start()).analyzeJson(t);
        final a = MecariAnalysis.fromCapiJson(t, json);
        _cache[t] = a;
        if (_cache.length > _cacheMax) _cache.remove(_cache.keys.first);
        return a;
      } catch (e) {
        lastError = '$e';
        return null;
      }
    });
  }

  final SingleFlight<String, MecariAnalysis?> _inFlight = SingleFlight();

  /// Memory pressure: drop the analysis cache (re-analysed on demand).
  void trim() => _cache.clear();
}

/// One place to ask: bundled content first (exact text), then the on-device engine for free text.
class Mecari {
  static MecariAnalysis? staticLookup(String text) => MecariStatic.instanceOrNull?.lookup(text);

  static Future<MecariAnalysis?> analyze(String text, {bool allowDevice = true}) async {
    final s = staticLookup(text) ?? (await MecariStatic.load())?.lookup(text);
    if (s != null) return s;
    if (!allowDevice) return null;
    return MecariDevice.instance.analyze(text);
  }
}
