// dart:ffi binding of TinyASR (github.com/dkaraush/tinyasr, Apache-2.0, C API include/tinyasr.h, library version 10).
//
// Offline speech recognition for the Linux desktop build (no system recognizer there): CI builds libtinyasr.so from
// the pinned source (native/tinyasr/PIN, native/tinyasr/build.sh) and bundles it next to the other engines
// (bundle/lib/libtinyasr.so). The model files (fa.tzf / ja.tzf + silero_vad.onnx) are NOT bundled: they download
// from the app's server only after the user agrees (asr_models.dart).
//
// One language per recognition (fa | ja), mono float PCM at 16 kHz in [-1, 1]. Returned strings are UTF-8 JSON owned by
// the native object, copied here before the next call. Not thread-safe per object: one isolate owns a model + session.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _VersionC = Uint32 Function();
typedef _VersionD = int Function();
typedef _LoadFileC = Pointer<Void> Function(Pointer<Utf8> asr, Pointer<Utf8> vad, Pointer<Utf8> err, Size errLen);
typedef _LoadFileD = Pointer<Void> Function(Pointer<Utf8> asr, Pointer<Utf8> vad, Pointer<Utf8> err, int errLen);
typedef _FreeC = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);
typedef _LangCountC = Uint32 Function(Pointer<Void>);
typedef _LangCountD = int Function(Pointer<Void>);
typedef _LangC = Pointer<Utf8> Function(Pointer<Void>, Uint32);
typedef _LangD = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _SetThreadsC = Void Function(Pointer<Void>, Uint32);
typedef _SetThreadsD = void Function(Pointer<Void>, int);
typedef _SessionNewC = Pointer<Void> Function(Pointer<Void> m, Pointer<Utf8> lang, Pointer<Void> clock, Uint32 beam, Int32 lowCpu, Pointer<Utf8> err, Size errLen);
typedef _SessionNewD = Pointer<Void> Function(Pointer<Void> m, Pointer<Utf8> lang, Pointer<Void> clock, int beam, int lowCpu, Pointer<Utf8> err, int errLen);
typedef _PushC = Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, Size);
typedef _PushD = Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, int);
typedef _FinishC = Pointer<Utf8> Function(Pointer<Void>);
typedef _FinishD = Pointer<Utf8> Function(Pointer<Void>);
typedef _FileNewC = Pointer<Void> Function(Pointer<Void> m, Pointer<Utf8> lang, Uint32 beam, Pointer<Utf8> err, Size errLen);
typedef _FileNewD = Pointer<Void> Function(Pointer<Void> m, Pointer<Utf8> lang, int beam, Pointer<Utf8> err, int errLen);
typedef _FilePushC = Void Function(Pointer<Void>, Pointer<Float>, Size);
typedef _FilePushD = void Function(Pointer<Void>, Pointer<Float>, int);
typedef _FileFinishC = Void Function(Pointer<Void>);
typedef _FileFinishD = void Function(Pointer<Void>);
typedef _FileNextC = Pointer<Utf8> Function(Pointer<Void>);
typedef _FileNextD = Pointer<Utf8> Function(Pointer<Void>);

/// The library version this binding speaks (tinyasr_version()).
const tinyAsrApiVersion = 10;

/// One recognized word with its time in seconds.
class AsrWord {
  const AsrWord(this.text, this.start, this.end);
  final String text;
  final double start, end;
  @override
  String toString() => text;
}

/// Joins recognized words into display text (Japanese words carry no spaces between them).
String joinAsrWords(Iterable<AsrWord> words, String lang) {
  final parts = <String>[];
  for (final w in words) {
    final t = w.text.trim();
    if (t.isEmpty || t.contains('\n')) continue;
    // a lone stop after a sentence that already ended («。» then «.») adds nothing
    if (parts.isNotEmpty && RegExp(r'^[.。!?！？؟]+$').hasMatch(t) && RegExp(r'[.。!?！？؟]$').hasMatch(parts.last)) continue;
    parts.add(t);
  }
  final text = lang == 'ja' ? parts.join() : parts.join(' ');
  // …and inside one word too: the model can emit «ね。.» as a single token (the live/mic path in CI did)
  return text.replaceAllMapped(_doubleStop, (m) => m[1]!);
}

/// A sentence end (。！？؟ ! ?) followed by more stops (. ． 。): the extra ones are dropped. A Persian/Latin «...» is
/// left alone (it starts with «.», not a sentence end).
final _doubleStop = RegExp(r'([。！？؟!?])[.．。]+');

class TinyAsrException implements Exception {
  TinyAsrException(this.message);
  final String message;
  @override
  String toString() => 'TinyASR: $message';
}

class TinyAsrLib {
  TinyAsrLib._(DynamicLibrary lib)
      : _version = lib.lookupFunction<_VersionC, _VersionD>('tinyasr_version'),
        _loadFile = lib.lookupFunction<_LoadFileC, _LoadFileD>('tinyasr_load_file'),
        _free = lib.lookupFunction<_FreeC, _FreeD>('tinyasr_free'),
        _langCount = lib.lookupFunction<_LangCountC, _LangCountD>('tinyasr_lang_count'),
        _lang = lib.lookupFunction<_LangC, _LangD>('tinyasr_lang'),
        _setThreads = lib.lookupFunction<_SetThreadsC, _SetThreadsD>('tinyasr_set_threads'),
        _sessionNew = lib.lookupFunction<_SessionNewC, _SessionNewD>('tinyasr_session_new'),
        _sessionPush = lib.lookupFunction<_PushC, _PushD>('tinyasr_session_push'),
        _sessionFinish = lib.lookupFunction<_FinishC, _FinishD>('tinyasr_session_finish'),
        _sessionFree = lib.lookupFunction<_FreeC, _FreeD>('tinyasr_session_free'),
        _fileNew = lib.lookupFunction<_FileNewC, _FileNewD>('tinyasr_file_new'),
        _filePush = lib.lookupFunction<_FilePushC, _FilePushD>('tinyasr_file_push'),
        _fileFinish = lib.lookupFunction<_FileFinishC, _FileFinishD>('tinyasr_file_finish'),
        _fileNext = lib.lookupFunction<_FileNextC, _FileNextD>('tinyasr_file_next'),
        _fileFree = lib.lookupFunction<_FreeC, _FreeD>('tinyasr_file_free');

  final _VersionD _version;
  final _LoadFileD _loadFile;
  final _FreeD _free;
  final _LangCountD _langCount;
  final _LangD _lang;
  final _SetThreadsD _setThreads;
  final _SessionNewD _sessionNew;
  final _PushD _sessionPush;
  final _FinishD _sessionFinish;
  final _FreeD _sessionFree;
  final _FileNewD _fileNew;
  final _FilePushD _filePush;
  final _FileFinishD _fileFinish;
  final _FileNextD _fileNext;
  final _FreeD _fileFree;

  /// Where the desktop build bundles the library; CN_TINYASR_LIB overrides it (CI tests).
  static String defaultPath() {
    final env = Platform.environment['CN_TINYASR_LIB'];
    if (env != null && env.isNotEmpty) return env;
    // same place as NativeLibs.path('tinyasr') (kept free of Flutter imports so `dart` can run the binding)
    final dir = File(Platform.resolvedExecutable).parent.path;
    if (Platform.isWindows) return '$dir${Platform.pathSeparator}tinyasr.dll';
    if (Platform.isLinux) return '$dir/lib/libtinyasr.so';
    return 'libtinyasr.so';
  }

  /// True when this build carries the library (Linux desktop builds from CI).
  static bool bundled([String? path]) {
    try {
      return File(path ?? defaultPath()).existsSync();
    } catch (_) {
      return false;
    }
  }

  static TinyAsrLib open([String? path]) {
    final l = TinyAsrLib._(DynamicLibrary.open(path ?? defaultPath()));
    final v = l.version;
    if (v != tinyAsrApiVersion) throw TinyAsrException('library version $v, expected $tinyAsrApiVersion');
    return l;
  }

  int get version => _version();

  /// Loads a recognizer (.tzf, uncompressed) and the Silero VAD (.onnx). Throws with the library's reason.
  TinyAsrModel load(String asrPath, String vadPath, {int threads = 2}) {
    final a = asrPath.toNativeUtf8(), v = vadPath.toNativeUtf8();
    final err = calloc<Uint8>(512).cast<Utf8>();
    try {
      final m = _loadFile(a, v, err, 512);
      if (m == nullptr) throw TinyAsrException(err.toDartString());
      if (threads > 1) _setThreads(m, threads);
      return TinyAsrModel._(this, m);
    } finally {
      calloc.free(a);
      calloc.free(v);
      calloc.free(err);
    }
  }
}

class TinyAsrModel {
  TinyAsrModel._(this._l, this._m);
  final TinyAsrLib _l;
  Pointer<Void> _m;

  List<String> get languages => [for (var i = 0; i < _l._langCount(_m); i++) _l._lang(_m, i).toDartString()];

  TinyAsrSession session(String lang, {int beam = 4}) {
    final c = lang.toNativeUtf8();
    final err = calloc<Uint8>(512).cast<Utf8>();
    try {
      final s = _l._sessionNew(_m, c, nullptr, beam, 0, err, 512);
      if (s == nullptr) throw TinyAsrException(err.toDartString());
      return TinyAsrSession._(_l, s);
    } finally {
      calloc.free(c);
      calloc.free(err);
    }
  }

  /// Whole recording at once (the full-context pass only): the words with their times.
  List<AsrWord> transcribe(Float32List pcm, String lang, {int beam = 4}) {
    final c = lang.toNativeUtf8();
    final err = calloc<Uint8>(512).cast<Utf8>();
    final f = _l._fileNew(_m, c, beam, err, 512);
    calloc.free(c);
    if (f == nullptr) {
      final e = err.toDartString();
      calloc.free(err);
      throw TinyAsrException(e);
    }
    calloc.free(err);
    final out = <AsrWord>[];
    void drain() {
      while (true) {
        final r = _l._fileNext(f);
        if (r == nullptr) break;
        out.addAll(_wordsOf(jsonDecode(r.toDartString())));
      }
    }

    try {
      const chunk = 16000 * 5;
      final buf = calloc<Float>(chunk);
      try {
        for (var i = 0; i < pcm.length; i += chunk) {
          final n = (pcm.length - i).clamp(0, chunk);
          buf.asTypedList(n).setRange(0, n, pcm, i);
          _l._filePush(f, buf, n);
          drain();
        }
      } finally {
        calloc.free(buf);
      }
      _l._fileFinish(f);
      drain();
    } finally {
      _l._fileFree(f);
    }
    return out;
  }

  void dispose() {
    if (_m == nullptr) return;
    _l._free(_m);
    _m = nullptr;
  }
}

/// Events of a live session (tinyasr_session_push / finish).
class AsrEvents {
  AsrEvents(this.committed, this.partial, this.endOfTurn);
  final List<AsrWord> committed;
  final List<AsrWord>? partial;

  /// The end-of-turn head at a pause said the sentence ends (p > 0.5).
  final bool endOfTurn;

  static AsrEvents parse(String json) {
    final committed = <AsrWord>[];
    List<AsrWord>? partial;
    var eou = false;
    final list = jsonDecode(json);
    if (list is List) {
      for (final e in list) {
        if (e is! Map) continue;
        switch (e['type']) {
          case 'commit':
          case 'replace':
            committed.addAll(_wordsOf(e['words']));
          case 'partial':
            partial = [..._wordsOf(e['open']), ..._wordsOf(e['tail'])];
          case 'eou':
            if ((e['p'] as num? ?? 0) > 0.5) eou = true;
        }
      }
    }
    return AsrEvents(committed, partial, eou);
  }
}

List<AsrWord> _wordsOf(Object? list) => [
      if (list is List)
        for (final w in list)
          if (w is Map) AsrWord('${w['text'] ?? ''}', (w['start'] as num? ?? 0).toDouble(), (w['end'] as num? ?? 0).toDouble()),
    ];

class TinyAsrSession {
  TinyAsrSession._(this._l, this._s);
  final TinyAsrLib _l;
  Pointer<Void> _s;
  Pointer<Float>? _buf;
  int _cap = 0;

  AsrEvents push(Float32List pcm) {
    if (_cap < pcm.length) {
      if (_buf != null) calloc.free(_buf!);
      _cap = pcm.length;
      _buf = calloc<Float>(_cap);
    }
    _buf!.asTypedList(pcm.length).setAll(0, pcm);
    final r = _l._sessionPush(_s, _buf!, pcm.length);
    return r == nullptr ? AsrEvents(const [], null, false) : AsrEvents.parse(r.toDartString());
  }

  AsrEvents finish() {
    final r = _l._sessionFinish(_s);
    return r == nullptr ? AsrEvents(const [], null, false) : AsrEvents.parse(r.toDartString());
  }

  void dispose() {
    if (_buf != null) calloc.free(_buf!);
    _buf = null;
    if (_s == nullptr) return;
    _l._sessionFree(_s);
    _s = nullptr;
  }
}

/// PCM16 little-endian bytes → float samples in [-1, 1].
Float32List pcm16ToFloat(Uint8List bytes) {
  final n = bytes.length ~/ 2;
  final bd = ByteData.sublistView(bytes, 0, n * 2);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Samples of a 16 kHz mono PCM16 WAV file (the test fixtures); throws on any other format.
Float32List readWav16kMono(Uint8List b) {
  final bd = ByteData.sublistView(b);
  if (b.length < 44 || String.fromCharCodes(b.sublist(0, 4)) != 'RIFF' || String.fromCharCodes(b.sublist(8, 12)) != 'WAVE') {
    throw const FormatException('not a WAV file');
  }
  var off = 12;
  int? rate, ch, bits;
  while (off + 8 <= b.length) {
    final id = String.fromCharCodes(b.sublist(off, off + 4));
    final len = bd.getUint32(off + 4, Endian.little);
    if (id == 'fmt ') {
      ch = bd.getUint16(off + 10, Endian.little);
      rate = bd.getUint32(off + 12, Endian.little);
      bits = bd.getUint16(off + 22, Endian.little);
    } else if (id == 'data') {
      if (rate != 16000 || ch != 1 || bits != 16) throw FormatException('need 16 kHz mono 16-bit, got $rate Hz $ch ch $bits bit');
      final end = (off + 8 + len).clamp(0, b.length);
      return pcm16ToFloat(Uint8List.sublistView(b, off + 8, end));
    }
    off += 8 + len + (len & 1);
  }
  throw const FormatException('WAV without data');
}
