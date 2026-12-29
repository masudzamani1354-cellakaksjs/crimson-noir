// The Linux desktop's speech recognizer: TinyASR on the computer itself (tinyasr_ffi.dart), fed by the microphone at
// 16 kHz mono PCM16 (package:record → parecord on Linux). Linux has no system recognizer, so this is the default
// there (speechInputForPlatform). Nothing is sent anywhere: the voice stays on the computer, only the recognized
// TEXT goes on to the screen that asked (conversation, course, assistant ...), exactly like the phone's recognizer.
//
// The recognizer runs in its own isolate (loading a model and decoding take whole seconds; the UI must not stop).
// The model for a language downloads only after the user agrees ([askDownload], a dialog from the app; or the
// «بسته‌های دانلودی» screen).
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../packs.dart';
import '../speech_input.dart';
import 'asr_models.dart';
import 'tinyasr_ffi.dart';

/// Microphone PCM16 stream at 16 kHz mono; a fake replaces it in tests.
abstract class PcmMic {
  Future<bool> hasPermission();
  Future<Stream<Uint8List>> start();
  Future<void> stop();
}

class RecordPcmMic implements PcmMic {
  AudioRecorder? _r;
  @override
  Future<bool> hasPermission() async => (_r ??= AudioRecorder()).hasPermission();
  @override
  Future<Stream<Uint8List>> start() async {
    final r = _r ??= AudioRecorder();
    return r.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, autoGain: true, noiseSuppress: true));
  }

  @override
  Future<void> stop() async {
    try {
      await _r?.stop();
    } catch (_) {}
  }
}

class TinyAsrSpeechInput implements SpeechInput {
  TinyAsrSpeechInput({PcmMic? mic, AsrModelStore? store, String? libPath, bool Function()? bundled})
      : _mic = mic ?? RecordPcmMic(),
        _store = store,
        _libPath = libPath,
        _bundled = bundled;
  final PcmMic _mic;
  final AsrModelStore? _store;
  final String? _libPath;
  final bool Function()? _bundled;

  static TinyAsrSpeechInput? _instance;
  static TinyAsrSpeechInput get I => _instance ??= TinyAsrSpeechInput();

  /// Asks the user whether to download the recognizer for [lang] (set by the app; null → no dialog, no download).
  static Future<bool> Function(String lang)? askDownload;

  AsrModelStore get store => _store ?? AsrModelStore.instance;
  bool get isBundled => _bundled?.call() ?? TinyAsrLib.bundled(_libPath);

  _Worker? _worker;
  bool _listening = false;
  Completer<void>? _stopReq;

  @override
  bool get listening => _listening;

  @override
  Future<bool> supports(String lang) async => isBundled && asrModels.containsKey(lang);

  Future<bool> _ensureModel(String lang) async {
    if (await store.ready(lang)) return true;
    final ask = askDownload;
    if (ask == null || !await ask(lang)) return false;
    final pack = packById(asrPackId(lang));
    if (pack != null) {
      await PackManager.instance.install(pack);
    } else {
      for (final f in [asrModels[lang]!, asrVad]) {
        if (!await store.installed(f)) await store.download(f, (_) {});
      }
    }
    return store.ready(lang);
  }

  Future<_Worker> _workerFor(String lang) async {
    final w = _worker;
    if (w != null && w.lang == lang && !w.dead) return w;
    w?.close();
    final nw = await _Worker.spawn(_libPath ?? TinyAsrLib.defaultPath(), await store.pathOf(asrModels[lang]!), await store.pathOf(asrVad), lang);
    return _worker = nw;
  }

  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async {
    if (!await supports(lang)) return const SttResult(SttOutcome.unavailable);
    if (_listening) return const SttResult(SttOutcome.cancelled);
    try {
      if (!await _ensureModel(lang)) return const SttResult(SttOutcome.cancelled, error: 'no_model');
    } catch (e) {
      return SttResult(SttOutcome.error, error: '$e');
    }
    if (!await _mic.hasPermission()) return const SttResult(SttOutcome.noPermission);
    _Worker w;
    try {
      w = await _workerFor(lang);
    } catch (e) {
      return SttResult(SttOutcome.error, error: '$e');
    }
    _listening = true;
    _stopReq = Completer<void>();
    final committed = <AsrWord>[];
    StreamSubscription<Uint8List>? sub;
    try {
      w.begin();
      final Stream<Uint8List> pcm;
      try {
        pcm = await _mic.start();
      } catch (e) {
        return SttResult(SttOutcome.error, error: 'mic: $e');
      }
      final started = DateTime.now();
      final ended = Completer<void>();
      sub = pcm.listen(w.push, onDone: () {
        if (!ended.isCompleted) ended.complete();
      }, onError: (Object _) {
        if (!ended.isCompleted) ended.complete();
      });
      var heard = false;
      final evSub = w.events.listen((e) {
        committed.addAll(e.committed);
        if (committed.isNotEmpty || (e.partial?.isNotEmpty ?? false)) heard = true;
        onPartial?.call(joinAsrWords([...committed, ...?e.partial], lang));
        if (e.endOfTurn && committed.isNotEmpty && !ended.isCompleted) ended.complete();
      });
      // nothing said for 10 s → give up quietly (the speaker pause itself ends a sentence: end-of-turn above)
      final idle = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!heard && DateTime.now().difference(started) > const Duration(seconds: 10) && !ended.isCompleted) ended.complete();
      });
      await Future.any([ended.future, _stopReq!.future, Future<void>.delayed(const Duration(seconds: 45))]);
      idle.cancel();
      await sub.cancel();
      sub = null;
      await _mic.stop();
      final last = await w.finish();
      await evSub.cancel();
      committed.addAll(last.committed);
      if (committed.isEmpty && (last.partial?.isNotEmpty ?? false)) committed.addAll(last.partial!);
      final text = joinAsrWords(committed, lang).trim();
      if (text.isEmpty) return const SttResult(SttOutcome.cancelled);
      onPartial?.call(text);
      return SttResult(SttOutcome.text, text: text, onDevice: true);
    } catch (e) {
      debugPrint('tinyasr listen: $e');
      return SttResult(SttOutcome.error, error: '$e');
    } finally {
      await sub?.cancel();
      _listening = false;
      _stopReq = null;
    }
  }

  @override
  Future<void> stop() async {
    final s = _stopReq;
    if (s != null && !s.isCompleted) s.complete();
  }

  /// Recognizes a recorded 16 kHz mono WAV (pronunciation lab takes) on the computer.
  Future<SttResult> recognizeWav(String path, String lang) async {
    if (!await supports(lang)) return const SttResult(SttOutcome.unavailable, error: 'unsupported');
    try {
      if (!await _ensureModel(lang)) return const SttResult(SttOutcome.unavailable, error: 'no_model');
      final w = await _workerFor(lang);
      final words = await w.file(path);
      final text = joinAsrWords(words, lang).trim();
      return text.isEmpty ? const SttResult(SttOutcome.cancelled) : SttResult(SttOutcome.text, text: text, onDevice: true);
    } catch (e) {
      return SttResult(SttOutcome.error, error: '$e');
    }
  }

  /// Frees the model (e.g. after the pack was removed).
  void unload() {
    _worker?.close();
    _worker = null;
  }
}

/// The isolate that owns the native model and session.
class _Worker {
  _Worker._(this.lang, this._iso, this._send, this._rx);
  final String lang;
  final Isolate _iso;
  final SendPort _send;
  final ReceivePort _rx;
  final _events = StreamController<AsrEvents>.broadcast();
  Completer<AsrEvents>? _final;
  Completer<List<AsrWord>>? _file;
  bool dead = false;

  Stream<AsrEvents> get events => _events.stream;

  static Future<_Worker> spawn(String lib, String asr, String vad, String lang) async {
    final rx = ReceivePort();
    final iso = await Isolate.spawn(_workerMain, [rx.sendPort, lib, asr, vad, lang], debugName: 'tinyasr-$lang');
    final first = Completer<SendPort>();
    late _Worker w;
    rx.listen((m) {
      if (m is List && m.isNotEmpty) {
        switch (m[0]) {
          case 'ready':
            first.complete(m[1] as SendPort);
          case 'error':
            if (!first.isCompleted) {
              first.completeError(TinyAsrException(m[1] as String));
            } else {
              w._fail(m[1] as String);
            }
          case 'ev':
            w._events.add(_decode(m));
          case 'file':
            final f = w._file;
            w._file = null;
            if (f != null && !f.isCompleted) f.complete(_decode([0, m[1], null, false]).committed);
          case 'done':
            final f = w._final;
            w._final = null;
            if (f != null && !f.isCompleted) f.complete(_decode(m));
        }
      }
    });
    try {
      final send = await first.future.timeout(const Duration(seconds: 60));
      return w = _Worker._(lang, iso, send, rx);
    } catch (_) {
      iso.kill(priority: Isolate.immediate);
      rx.close();
      rethrow;
    }
  }

  static AsrEvents _decode(List m) {
    List<AsrWord> ws(Object? l) => [for (final x in (l as List? ?? const [])) if (x is List) AsrWord(x[0] as String, (x[1] as num).toDouble(), (x[2] as num).toDouble())];
    return AsrEvents(ws(m[1]), m[2] == null ? null : ws(m[2]), m[3] as bool);
  }

  void _fail(String msg) {
    final f = _final;
    _final = null;
    if (f != null && !f.isCompleted) f.completeError(TinyAsrException(msg));
    final g = _file;
    _file = null;
    if (g != null && !g.isCompleted) g.completeError(TinyAsrException(msg));
  }

  Future<List<AsrWord>> file(String path) {
    final f = _file = Completer<List<AsrWord>>();
    _send.send(['file', path]);
    return f.future.timeout(const Duration(minutes: 2));
  }

  void begin() => _send.send(const ['begin']);
  void push(Uint8List pcm) => _send.send(TransferableTypedData.fromList([pcm]));
  Future<AsrEvents> finish() {
    final f = _final = Completer<AsrEvents>();
    _send.send(const ['finish']);
    return f.future.timeout(const Duration(seconds: 30), onTimeout: () => AsrEvents(const [], null, false));
  }

  void close() {
    dead = true;
    _send.send(const ['quit']);
    Future<void>.delayed(const Duration(seconds: 2), () => _iso.kill());
    _rx.close();
    _events.close();
  }
}

List<List<Object>> _enc(List<AsrWord> ws) => [for (final w in ws) [w.text, w.start, w.end]];

void _workerMain(List args) {
  final out = args[0] as SendPort;
  TinyAsrModel model;
  try {
    final lib = TinyAsrLib.open(args[1] as String);
    model = lib.load(args[2] as String, args[3] as String);
  } catch (e) {
    out.send(['error', '$e']);
    return;
  }
  final lang = args[4] as String;
  final rx = ReceivePort();
  TinyAsrSession? s;
  out.send(['ready', rx.sendPort]);
  rx.listen((m) {
    try {
      if (m is TransferableTypedData) {
        final ss = s;
        if (ss == null) return;
        final e = ss.push(pcm16ToFloat(m.materialize().asUint8List()));
        if (e.committed.isNotEmpty || e.partial != null || e.endOfTurn) {
          out.send(['ev', _enc(e.committed), e.partial == null ? null : _enc(e.partial!), e.endOfTurn]);
        }
      } else if (m is List) {
        switch (m[0]) {
          case 'begin':
            s?.dispose();
            s = model.session(lang);
          case 'finish':
            final ss = s;
            s = null;
            if (ss == null) {
              out.send(['done', const <List<Object>>[], null, false]);
            } else {
              final e = ss.finish();
              ss.dispose();
              out.send(['done', _enc(e.committed), e.partial == null ? null : _enc(e.partial!), e.endOfTurn]);
            }
          case 'file':
            final pcm = readWav16kMono(File(m[1] as String).readAsBytesSync());
            out.send(['file', _enc(model.transcribe(pcm, lang))]);
          case 'quit':
            s?.dispose();
            model.dispose();
            rx.close();
        }
      }
    } catch (e) {
      out.send(['error', '$e']);
    }
  });
}
