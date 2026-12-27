// dart:ffi binding of the Mecari C ABI (pymecari's mecari_capi.h, ABI v1) over the official Google Mecari core.
// Android: libmecari_capi.so (arm64-v8a) is built from source with the NDK in CI (native/mecari/build_android.sh)
// and shipped in jniLibs. The model is a downloaded, SHA-256-checked raw FlatBuffer (.bin) that is memory-mapped
// read-only and used in place (MECARI_CREATE_NO_COPY), so it is not copied onto the Dart or native heap.
// The same binding is tested against the Linux build of the library (test/mecari_ffi_test.dart, when present).
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

class MecariException implements Exception {
  MecariException(this.where, this.code, this.message);
  final String where;
  final int code;
  final String message;
  @override
  String toString() => 'Mecari $where ($code): $message';
}

typedef _U32N = Uint32 Function();
typedef _U32D = int Function();
typedef _CreateExN = Int32 Function(Pointer<Uint8>, Size, Uint64, Uint32, Pointer<Pointer<Void>>, Pointer<Pointer<Utf8>>);
typedef _CreateExD = int Function(Pointer<Uint8>, int, int, int, Pointer<Pointer<Void>>, Pointer<Pointer<Utf8>>);
typedef _DestroyN = Void Function(Pointer<Void>);
typedef _DestroyD = void Function(Pointer<Void>);
typedef _InfoN = Int32 Function(Pointer<Void>, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _InfoD = int Function(Pointer<Void>, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _AnalyzeN = Int32 Function(Pointer<Void>, Pointer<Utf8>, Size, Int32, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _AnalyzeD = int Function(Pointer<Void>, Pointer<Utf8>, int, int, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _CreateN = Int32 Function(Pointer<Uint8>, Size, Uint64, Pointer<Pointer<Void>>, Pointer<Pointer<Utf8>>);
typedef _CreateD = int Function(Pointer<Uint8>, int, int, Pointer<Pointer<Void>>, Pointer<Pointer<Utf8>>);
typedef _AnalyzeJsonN = Int32 Function(Pointer<Void>, Pointer<Utf8>, Size, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _AnalyzeJsonD = int Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>);
typedef _FreeN = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);

// libc (memory mapping of the model file)
typedef _OpenN = Int32 Function(Pointer<Utf8>, Int32);
typedef _OpenD = int Function(Pointer<Utf8>, int);
typedef _CloseN = Int32 Function(Int32);
typedef _CloseD = int Function(int);
typedef _MmapN = Pointer<Void> Function(Pointer<Void>, Size, Int32, Int32, Int32, IntPtr);
typedef _MmapD = Pointer<Void> Function(Pointer<Void>, int, int, int, int, int);
typedef _MunmapN = Int32 Function(Pointer<Void>, Size);
typedef _MunmapD = int Function(Pointer<Void>, int);

const int _kOutputJson = 0;
const int _kCreateNoCopy = 1;

class MecariFfi {
  // The ABI v1 base calls (mecari_engine_create / mecari_engine_analyze_json) are used when the library lacks the
  // minor-version additions (create_ex, analyze): the prebuilt desktop libraries (uMecari v0.1.0-preview.2) are
  // built from a pymecari commit without them. The header documents MECARI_OUTPUT_JSON as exactly the
  // analyze_json output, and create_ex with flags 0 as exactly create.
  MecariFfi._(DynamicLibrary lib)
      : abiVersion = lib.lookupFunction<_U32N, _U32D>('mecari_capi_abi_version')(),
        _createEx = lib.providesSymbol('mecari_engine_create_ex') ? lib.lookupFunction<_CreateExN, _CreateExD>('mecari_engine_create_ex') : null,
        _create = lib.lookupFunction<_CreateN, _CreateD>('mecari_engine_create'),
        _destroy = lib.lookupFunction<_DestroyN, _DestroyD>('mecari_engine_destroy'),
        _info = lib.lookupFunction<_InfoN, _InfoD>('mecari_engine_info_json'),
        _analyze = lib.providesSymbol('mecari_engine_analyze') ? lib.lookupFunction<_AnalyzeN, _AnalyzeD>('mecari_engine_analyze') : null,
        _analyzeJson = lib.lookupFunction<_AnalyzeJsonN, _AnalyzeJsonD>('mecari_engine_analyze_json'),
        _free = lib.lookupFunction<_FreeN, _FreeD>('mecari_free') {
    if (abiVersion != 1) throw MecariException('open', -1, 'C ABI version $abiVersion (expected 1)');
  }

  /// Opens the library ("libmecari_capi.so" on Android: found in the APK's native libs).
  factory MecariFfi.open([String path = 'libmecari_capi.so']) => MecariFfi._(DynamicLibrary.open(path));

  final int abiVersion;
  final _CreateExD? _createEx;
  final _CreateD _create;
  final _DestroyD _destroy;
  final _InfoD _info;
  final _AnalyzeD? _analyze;
  final _AnalyzeJsonD _analyzeJson;
  final _FreeD _free;

  String _takeErr(Pointer<Pointer<Utf8>> err) {
    final p = err.value;
    if (p == nullptr) return '';
    final s = p.toDartString();
    _free(p.cast());
    return s;
  }

  /// Loads a model file (raw .bin FlatBuffer, memory-mapped; .xz or unmappable files are read and copied).
  MecariEngine load(String modelPath) {
    final file = File(modelPath);
    final len = file.lengthSync();
    final mapped = _createEx == null ? null : _MappedFile.tryMap(modelPath, len); // in-place use needs create_ex
    Pointer<Uint8> data;
    var flags = 0;
    if (mapped != null) {
      data = mapped.ptr.cast();
      flags = _kCreateNoCopy;
    } else {
      final bytes = file.readAsBytesSync();
      data = malloc<Uint8>(bytes.length);
      data.asTypedList(bytes.length).setAll(0, bytes);
    }
    final out = calloc<Pointer<Void>>();
    final err = calloc<Pointer<Utf8>>();
    try {
      final cx = _createEx;
      final rc = cx != null ? cx(data, len, 0, flags, out, err) : _create(data, len, 0, out, err);
      if (rc != 0) {
        final msg = _takeErr(err);
        mapped?.unmap();
        throw MecariException('create', rc, msg);
      }
      return MecariEngine._(this, out.value, mapped);
    } finally {
      if (mapped == null) malloc.free(data); // copied by the library
      calloc.free(out);
      calloc.free(err);
    }
  }
}

class MecariEngine {
  MecariEngine._(this._ffi, this._ptr, this._mapped);
  final MecariFfi _ffi;
  Pointer<Void> _ptr;
  final _MappedFile? _mapped;

  bool get isOpen => _ptr != nullptr;

  String _call(String where, int Function(Pointer<Pointer<Utf8>>, Pointer<Size>, Pointer<Pointer<Utf8>>) f) {
    if (!isOpen) throw MecariException(where, -1, 'engine closed');
    final out = calloc<Pointer<Utf8>>();
    final len = calloc<Size>();
    final err = calloc<Pointer<Utf8>>();
    try {
      final rc = f(out, len, err);
      if (rc != 0) throw MecariException(where, rc, _ffi._takeErr(err));
      final p = out.value;
      final s = utf8.decode(p.cast<Uint8>().asTypedList(len.value));
      _ffi._free(p.cast());
      return s;
    } finally {
      calloc.free(out);
      calloc.free(len);
      calloc.free(err);
    }
  }

  /// {"has_pitch_accent":…, "pron_type":"readings"|…, "model_kind":…}
  Map<String, dynamic> info() => jsonDecode(_call('info', (o, l, e) => _ffi._info(_ptr, o, l, e))) as Map<String, dynamic>;

  /// The ABI's analysis JSON (MECARI_OUTPUT_JSON) of [text].
  String analyzeJson(String text) {
    final bytes = Uint8List.fromList(utf8.encode(text));
    final p = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    p.asTypedList(bytes.length).setAll(0, bytes);
    try {
      final a = _ffi._analyze;
      return _call('analyze', (o, l, e) => a != null ? a(_ptr, p.cast(), bytes.length, _kOutputJson, o, l, e) : _ffi._analyzeJson(_ptr, p.cast(), bytes.length, o, l, e));
    } finally {
      malloc.free(p);
    }
  }

  void dispose() {
    if (!isOpen) return;
    _ffi._destroy(_ptr);
    _ptr = nullptr;
    _mapped?.unmap();
  }
}

/// Read-only private mapping of a whole file (Linux/Android libc). Null when mapping is not possible.
class _MappedFile {
  _MappedFile(this.ptr, this.len, this._munmap);
  final Pointer<Void> ptr;
  final int len;
  final _MunmapD _munmap;

  static _MappedFile? tryMap(String path, int len) {
    if (!(Platform.isAndroid || Platform.isLinux) || len <= 0) return null;
    try {
      final libc = DynamicLibrary.process();
      final open = libc.lookupFunction<_OpenN, _OpenD>('open');
      final close = libc.lookupFunction<_CloseN, _CloseD>('close');
      final mmap = libc.lookupFunction<_MmapN, _MmapD>('mmap');
      final munmap = libc.lookupFunction<_MunmapN, _MunmapD>('munmap');
      final cpath = path.toNativeUtf8();
      final fd = open(cpath, 0 /* O_RDONLY */);
      malloc.free(cpath);
      if (fd < 0) return null;
      final p = mmap(nullptr, len, 1 /* PROT_READ */, 2 /* MAP_PRIVATE */, fd, 0);
      close(fd);
      if (p.address == -1 || p == nullptr || p.address % 8 != 0) return null;
      return _MappedFile(p, len, munmap);
    } catch (_) {
      return null;
    }
  }

  void unmap() => _munmap(ptr, len);
}
