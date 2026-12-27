// On-device VOICEVOX CORE 0.17.1 through its C API (dart:ffi). Speaks ANY Japanese sentence offline.
//
// Android: libvoicevox_core.so + libvoicevox_onnxruntime.so ship in jniLibs/arm64-v8a (CI downloads them with
// VOICEVOX's official downloader); the Open JTalk dictionary and the bundled .vvm voice models are assets that
// are unpacked once to the app's files dir. Extra .vvm models can be downloaded from VOICEVOX's public
// voicevox_vvm GitHub release. The same binding is tested in the sandbox against the Linux C API
// (test/voicevox_ffi_test.dart). The app runs it behind a flag (Settings → صدا), because a crash in native code
// cannot be caught; any Dart-side failure falls back to the next engine.
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../reading_guard.dart' show sameReading, queryReading;

final class _LoadOrtOpts extends Struct {
  external Pointer<Utf8> filename;
}

final class _InitOpts extends Struct {
  @Int32()
  external int accelerationMode;
  @Uint16()
  external int cpuNumThreads;
}

final class _LoadModelOpts extends Struct {
  @Int32()
  external int onExisting;
}

final class _SynthOpts extends Struct {
  @Bool()
  external bool enableInterrogativeUpspeak;
}

typedef _MakeOrtOptsN = _LoadOrtOpts Function();
typedef _LoadOrtN = Int32 Function(_LoadOrtOpts, Pointer<Pointer<Void>>);
typedef _LoadOrtD = int Function(_LoadOrtOpts, Pointer<Pointer<Void>>);
typedef _OjtNewN = Int32 Function(Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _OjtNewD = int Function(Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _MakeInitN = _InitOpts Function();
typedef _SynNewN = Int32 Function(Pointer<Void>, Pointer<Void>, _InitOpts, Pointer<Pointer<Void>>);
typedef _SynNewD = int Function(Pointer<Void>, Pointer<Void>, _InitOpts, Pointer<Pointer<Void>>);
typedef _VmOpenN = Int32 Function(Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _VmOpenD = int Function(Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _VmDeleteN = Void Function(Pointer<Void>);
typedef _VmDeleteD = void Function(Pointer<Void>);
typedef _MakeLoadModelN = _LoadModelOpts Function();
typedef _LoadModelN = Int32 Function(Pointer<Void>, Pointer<Void>, _LoadModelOpts);
typedef _LoadModelD = int Function(Pointer<Void>, Pointer<Void>, _LoadModelOpts);
typedef _AqN = Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint32, Pointer<Pointer<Utf8>>);
typedef _AqD = int Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Pointer<Utf8>>);
typedef _MakeSynthN = _SynthOpts Function();
typedef _SynthN = Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint32, _SynthOpts, Pointer<UintPtr>, Pointer<Pointer<Uint8>>);
typedef _SynthD = int Function(Pointer<Void>, Pointer<Utf8>, int, _SynthOpts, Pointer<UintPtr>, Pointer<Pointer<Uint8>>);
typedef _JsonFreeN = Void Function(Pointer<Utf8>);
typedef _JsonFreeD = void Function(Pointer<Utf8>);
typedef _WavFreeN = Void Function(Pointer<Uint8>);
typedef _WavFreeD = void Function(Pointer<Uint8>);
typedef _VmIdN = Void Function(Pointer<Void>, Pointer<Uint8>);
typedef _VmIdD = void Function(Pointer<Void>, Pointer<Uint8>);
typedef _UnloadN = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef _UnloadD = int Function(Pointer<Void>, Pointer<Uint8>);
typedef _ErrMsgN = Pointer<Utf8> Function(Int32);
typedef _ErrMsgD = Pointer<Utf8> Function(int);
typedef _VersionN = Pointer<Utf8> Function();

class VoicevoxException implements Exception {
  VoicevoxException(this.step, this.code, this.message);
  final String step;
  final int code;
  final String message;
  @override
  String toString() => 'VOICEVOX $step failed ($code): $message';
}

/// Prosody applied on top of a style.
class VvProsody {
  const VvProsody({this.speed = 1, this.pitch = 0, this.intonation = 1, this.volume = 1, this.pre = 0.05, this.post = 0.12, this.pause = 1});
  final double speed, pitch, intonation, volume, pre, post;

  /// Scales the pauses at punctuation (pause_mora), per emotion (voices.json "pause"); 1 = engine default.
  final double pause;
}

/// One synthesis: WAV bytes plus per-mora timings for karaoke ([text, startMs, endMs]).
class VvResult {
  VvResult(this.wav, this.moras);
  final Uint8List wav;
  final List<(String, int, int)> moras;
}

/// Synchronous binding (call it from a background isolate: synthesis takes ~0.5–2 s per sentence).
class VoicevoxCore {
  VoicevoxCore._(this._lib);
  final DynamicLibrary _lib;
  Pointer<Void> _syn = nullptr;
  /// Loaded models (path → 16-byte model id), least recently used first. Each model holds its ONNX sessions in
  /// native memory (tens to hundreds of MB), so at most [maxLoaded] stay loaded; the oldest is unloaded with
  /// voicevox_synthesizer_unload_voice_model (VOICEVOX CORE 0.17.1 C API, audit 2026-12-27).
  final LinkedHashMap<String, Uint8List> _loaded = LinkedHashMap();
  int maxLoaded = 3;
  int get loadedCount => _loaded.length;
  List<String> get loadedPaths => _loaded.keys.toList();

  /// [corePath]: 'libvoicevox_core.so' on Android (found in the APK's native lib dir), a full path in tests.
  static VoicevoxCore open({required String corePath, required String onnxruntimePath, required String dictDir, int threads = 2}) {
    final core = VoicevoxCore._(DynamicLibrary.open(corePath));
    core._init(onnxruntimePath, dictDir, threads);
    return core;
  }

  String get version => _lib.lookupFunction<_VersionN, _VersionN>('voicevox_get_version')().toDartString();

  String _err(int code) => _lib.lookupFunction<_ErrMsgN, _ErrMsgD>('voicevox_error_result_to_message')(code).toDartString();

  void _check(String step, int code) {
    if (code != 0) throw VoicevoxException(step, code, _err(code));
  }

  void _init(String ortPath, String dictDir, int threads) {
    final makeOrt = _lib.lookupFunction<_MakeOrtOptsN, _MakeOrtOptsN>('voicevox_make_default_load_onnxruntime_options');
    final loadOrt = _lib.lookupFunction<_LoadOrtN, _LoadOrtD>('voicevox_onnxruntime_load_once');
    final ojtNew = _lib.lookupFunction<_OjtNewN, _OjtNewD>('voicevox_open_jtalk_rc_new');
    final makeInit = _lib.lookupFunction<_MakeInitN, _MakeInitN>('voicevox_make_default_initialize_options');
    final synNew = _lib.lookupFunction<_SynNewN, _SynNewD>('voicevox_synthesizer_new');
    using((arena) {
      final ortOut = arena<Pointer<Void>>();
      final o = makeOrt();
      o.filename = ortPath.toNativeUtf8(allocator: arena);
      _check('onnxruntime_load_once', loadOrt(o, ortOut));
      final ojtOut = arena<Pointer<Void>>();
      _check('open_jtalk_rc_new', ojtNew(dictDir.toNativeUtf8(allocator: arena), ojtOut));
      final init = makeInit();
      init.cpuNumThreads = threads;
      final synOut = arena<Pointer<Void>>();
      _check('synthesizer_new', synNew(ortOut.value, ojtOut.value, init, synOut));
      _syn = synOut.value;
    });
  }

  bool isLoaded(String vvmPath) => _loaded.containsKey(vvmPath);

  void loadModel(String vvmPath) {
    final hit = _loaded.remove(vvmPath);
    if (hit != null) {
      _loaded[vvmPath] = hit; // most recently used last
      return;
    }
    final open = _lib.lookupFunction<_VmOpenN, _VmOpenD>('voicevox_voice_model_file_open');
    final del = _lib.lookupFunction<_VmDeleteN, _VmDeleteD>('voicevox_voice_model_file_delete');
    final idOf = _lib.lookupFunction<_VmIdN, _VmIdD>('voicevox_voice_model_file_id');
    final makeLoad = _lib.lookupFunction<_MakeLoadModelN, _MakeLoadModelN>('voicevox_make_default_load_voice_model_options');
    final load = _lib.lookupFunction<_LoadModelN, _LoadModelD>('voicevox_synthesizer_load_voice_model');
    final id = using((arena) {
      final out = arena<Pointer<Void>>();
      _check('voice_model_file_open', open(vvmPath.toNativeUtf8(allocator: arena), out));
      try {
        final idBuf = arena<Uint8>(16);
        idOf(out.value, idBuf);
        final opts = makeLoad();
        opts.onExisting = 2; // skip if already loaded
        _check('load_voice_model', load(_syn, out.value, opts));
        return Uint8List.fromList(idBuf.asTypedList(16));
      } finally {
        del(out.value);
      }
    });
    _loaded[vvmPath] = id;
    while (_loaded.length > maxLoaded) {
      _unload(_loaded.keys.first);
    }
  }

  void _unload(String vvmPath) {
    final id = _loaded.remove(vvmPath);
    if (id == null) return;
    final unload = _lib.lookupFunction<_UnloadN, _UnloadD>('voicevox_synthesizer_unload_voice_model');
    using((arena) {
      final p = arena<Uint8>(16);
      p.asTypedList(16).setAll(0, id);
      final rc = unload(_syn, p);
      // ignore: avoid_print
      if (rc != 0) print('voicevox: unload $vvmPath failed: ${_err(rc)}');
    });
  }

  /// Unloads every model but the [keep] most recently used (memory pressure: keep = 0 or 1).
  void trimTo(int keep) {
    while (_loaded.length > keep) {
      _unload(_loaded.keys.first);
    }
  }

  void unloadAll() => trimTo(0);

  /// AudioQuery JSON for [text] (camelCase keys, VOICEVOX ENGINE compatible).
  Map<String, dynamic> audioQuery(String text, int style) {
    final aq = _lib.lookupFunction<_AqN, _AqD>('voicevox_synthesizer_create_audio_query');
    final free = _lib.lookupFunction<_JsonFreeN, _JsonFreeD>('voicevox_string_free');
    return using((arena) {
      final out = arena<Pointer<Utf8>>();
      _check('create_audio_query', aq(_syn, text.toNativeUtf8(allocator: arena), style, out));
      final s = out.value.toDartString();
      free(out.value);
      return jsonDecode(s) as Map<String, dynamic>;
    });
  }

  Uint8List synthesisQuery(Map<String, dynamic> query, int style) {
    final syn = _lib.lookupFunction<_SynthN, _SynthD>('voicevox_synthesizer_synthesis');
    final makeOpts = _lib.lookupFunction<_MakeSynthN, _MakeSynthN>('voicevox_make_default_synthesis_options');
    final wavFree = _lib.lookupFunction<_WavFreeN, _WavFreeD>('voicevox_bytes_free');
    return using((arena) {
      final len = arena<UintPtr>();
      final wav = arena<Pointer<Uint8>>();
      _check('synthesis', syn(_syn, jsonEncode(query).toNativeUtf8(allocator: arena), style, makeOpts(), len, wav));
      final bytes = Uint8List.fromList(wav.value.asTypedList(len.value));
      wavFree(wav.value);
      return bytes;
    });
  }

  VvResult tts(String text, int style, [VvProsody p = const VvProsody()]) {
    final q = preparedQuery(text, style, p);
    return VvResult(synthesisQuery(q, style), moraTimings(q));
  }

  /// [tts] with the reading guard (reading_guard.dart): Open JTalk's reading of [text] is compared with
  /// [expected]; when they differ, [kanaText] (the same words written in kana) is synthesised instead, so the
  /// audio says the verified reading. Without [expected], the kana text is used whenever it differs from [text].
  VvResult ttsGuarded(String text, int style, VvProsody p, {String? kanaText, String? expected}) =>
      _synth(guardedQuery(text, style, p, kanaText: kanaText, expected: expected), style);

  VvResult _synth(Map<String, dynamic> q, int style) => VvResult(synthesisQuery(q, style), moraTimings(q));

  /// The AudioQuery [ttsGuarded] synthesises.
  Map<String, dynamic> guardedQuery(String text, int style, VvProsody p, {String? kanaText, String? expected}) {
    final useKana = kanaText != null && kanaText.isNotEmpty && kanaText != text;
    if (!useKana) return preparedQuery(text, style, p);
    if (expected != null) {
      final q = preparedQuery(text, style, p);
      if (sameReading(queryReading(q), expected)) return q; // Open JTalk already reads it right: keep its accent
    }
    return preparedQuery(kanaText, style, p);
  }

  /// The AudioQuery of [text] for [style] with the prosody [p] applied (what [tts] synthesises).
  Map<String, dynamic> preparedQuery(String text, int style, [VvProsody p = const VvProsody()]) {
    final q = audioQuery(text, style);
    q['speedScale'] = p.speed;
    q['pitchScale'] = p.pitch;
    q['intonationScale'] = p.intonation;
    q['volumeScale'] = p.volume;
    q['prePhonemeLength'] = p.pre;
    q['postPhonemeLength'] = p.post;
    q['outputSamplingRate'] = 24000;
    if (p.pause != 1) scalePauses(q, p.pause);
    return q;
  }

  /// Multiplies every punctuation pause (pause_mora vowel length) by [k] (same as data/voice/gen_audio.py).
  static void scalePauses(Map<String, dynamic> q, double k) {
    for (final ap in (q['accent_phrases'] ?? q['accentPhrases']) as List) {
      final pm = (ap as Map)['pause_mora'] ?? ap['pauseMora'];
      if (pm is Map) {
        final key = pm.containsKey('vowel_length') ? 'vowel_length' : 'vowelLength';
        final v = (pm[key] as num?)?.toDouble();
        if (v != null) pm[key] = v * k;
      }
    }
  }

  /// Per-mora [text, startMs, endMs] in the final audio (same formula as data/voice/gen_audio.py).
  static List<(String, int, int)> moraTimings(Map<String, dynamic> q) {
    final sp = (q['speedScale'] as num?)?.toDouble() ?? 1;
    var t = ((q['prePhonemeLength'] as num?)?.toDouble() ?? 0.1) / sp;
    final out = <(String, int, int)>[];
    for (final ap in (q['accent_phrases'] ?? q['accentPhrases']) as List) {
      for (final m in (ap as Map)['moras'] as List) {
        final mm = m as Map;
        final d = (((mm['consonant_length'] ?? mm['consonantLength']) as num?)?.toDouble() ?? 0) + (((mm['vowel_length'] ?? mm['vowelLength']) as num?)?.toDouble() ?? 0);
        final dd = d / sp;
        out.add((mm['text'] as String, (t * 1000).round(), ((t + dd) * 1000).round()));
        t += dd;
      }
      final pm = ap['pause_mora'] ?? ap['pauseMora'];
      if (pm is Map) t += (((pm['vowel_length'] ?? pm['vowelLength']) as num?)?.toDouble() ?? 0) / sp;
    }
    return out;
  }

  static bool get platformSupported => Platform.isAndroid || Platform.isLinux || Platform.isWindows;
}
