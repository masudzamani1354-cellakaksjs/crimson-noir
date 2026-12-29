// Linux microphone: TinyASR offline recognizer (binding, model packs, the SpeechInput the Linux build uses).
//
// The native parts run when CI provides them (branch-check job tinyasr-linux, desktop-linux.yml):
//   CN_TINYASR_LIB=<libtinyasr.so>  CN_TINYASR_MODELS=<dir with fa.tzf, ja.tzf, silero_vad.onnx>
// and recognize the WAV fixtures in test/fixtures/asr (16 kHz mono, Edge voices: «سلام. امروز هوا خیلی خوب است.» and
// «今日はとてもいい天気ですね。»). Everything else (event parsing, WAV reading, SHA-256 + unpack of the packs, the
// shared VAD, the consent path) runs everywhere.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crimson_noir/audio/asr/asr_models.dart';
import 'package:crimson_noir/audio/asr/tinyasr_ffi.dart';
import 'package:crimson_noir/audio/asr/tinyasr_speech_input.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/platform/desktop.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _lib = Platform.environment['CN_TINYASR_LIB'] ?? '';
final _models = Platform.environment['CN_TINYASR_MODELS'] ?? '';
final _native = _lib.isNotEmpty && _models.isNotEmpty && File(_lib).existsSync();

Uint8List _fixture(String lang) => File('test/fixtures/asr/${lang}_16k.wav').readAsBytesSync();

class _FakeMic implements PcmMic {
  _FakeMic(this.pcm16);
  final Uint8List pcm16;
  StreamController<Uint8List>? _c;
  bool stopped = false;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<Stream<Uint8List>> start() async {
    final c = _c = StreamController<Uint8List>();
    unawaited(() async {
      // 100 ms chunks, then 2 s of silence (the speaker stops), like a real microphone
      const step = 3200;
      for (var i = 0; i < pcm16.length && !c.isClosed; i += step) {
        c.add(Uint8List.sublistView(pcm16, i, (i + step).clamp(0, pcm16.length)));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      for (var k = 0; k < 20 && !c.isClosed; k++) {
        c.add(Uint8List(step));
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      if (!c.isClosed) await c.close();
    }());
    return c.stream;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    await _c?.close();
  }
}

/// PCM16 data chunk of a WAV fixture.
Uint8List _pcmOf(Uint8List wav) {
  final f = readWav16kMono(wav);
  final out = ByteData(f.length * 2);
  for (var i = 0; i < f.length; i++) {
    out.setInt16(i * 2, (f[i] * 32768).round().clamp(-32768, 32767), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// A store over CN_TINYASR_MODELS (markers written, as a finished download would).
AsrModelStore _storeOver(String dir) {
  final tmp = Directory.systemTemp.createTempSync('asr');
  for (final f in [asrVad, ...asrModels.values]) {
    final src = File(p.join(dir, f.unpacked));
    if (!src.existsSync()) continue;
    Link(p.join(tmp.path, f.unpacked)).createSync(src.absolute.path);
    File(p.join(tmp.path, '${f.unpacked}.sha256')).writeAsStringSync(f.sha256);
  }
  return AsrModelStore(dir: () async => tmp.path);
}

void main() {
  group('pure', () {
    test('fixtures are 16 kHz mono PCM16', () {
      for (final l in ['fa', 'ja']) {
        final pcm = readWav16kMono(_fixture(l));
        expect(pcm.length, greaterThan(16000 * 2), reason: l);
      }
      expect(() => readWav16kMono(Uint8List.fromList(utf8.encode('not a wav file at all, really not, no header here....'))), throwsFormatException);
    });

    test('session events: commit / partial / end of turn', () {
      final e = AsrEvents.parse(jsonEncode([
        {'type': 'commit', 'words': [{'text': 'سلام.', 'start': 0.2, 'end': 0.3}]},
        {'type': 'partial', 'open': [{'text': 'امروز', 'start': 0.6, 'end': 0.7}], 'tail': [{'text': 'هوا', 'start': 1.0, 'end': 1.4}]},
        {'type': 'eou', 'at': 1.5, 'p': 0.93},
      ]));
      expect(e.committed.map((w) => w.text), ['سلام.']);
      expect(e.partial!.map((w) => w.text), ['امروز', 'هوا']);
      expect(e.endOfTurn, isTrue);
      expect(AsrEvents.parse('[{"type":"eou","at":1,"p":0.3}]').endOfTurn, isFalse);
      expect(joinAsrWords(const [AsrWord('今日は', 0, 1), AsrWord('天気', 1, 2)], 'ja'), '今日は天気');
      expect(joinAsrWords(const [AsrWord('いい天気ですね。', 0, 1), AsrWord('.', 1, 2)], 'ja'), 'いい天気ですね。');
      // the stop inside one token (the mic path's «ね。.»), and a Persian «...» left alone
      expect(joinAsrWords(const [AsrWord('いい天気ですね。.', 0, 1)], 'ja'), 'いい天気ですね。');
      expect(joinAsrWords(const [AsrWord('ですね', 0, 1), AsrWord('。.', 1, 2)], 'ja'), 'ですね。');
      expect(joinAsrWords(const [AsrWord('خوب', 0, 1), AsrWord('است...', 1, 2)], 'fa'), 'خوب است...');
      expect(joinAsrWords(const [AsrWord('سلام.', 0, 1), AsrWord('امروز', 1, 2), AsrWord('\n', 2, 2)], 'fa'), 'سلام. امروز');
    });

    test('model files: pinned sizes + SHA-256 match the backend proxy (asr_models.ts)', () {
      final ts = File('../backend/src/asr_models.ts').readAsStringSync();
      for (final f in [asrVad, ...asrModels.values]) {
        expect(ts, contains('"${f.name}": { size: ${f.bytes}, sha256: "${f.sha256}" }'), reason: f.name);
      }
      final pack = asrPack('ja');
      expect(pack.id, 'asr-offline-ja');
      expect(pack.files.map((f) => f.name), ['ja.tzf.gz', 'silero_vad.onnx.gz']);
      expect(pack.files.every((f) => f.kind == PackFileKind.asrModel && f.url.startsWith('/v1/asr/model/')), isTrue);
      expect(asrPack('fa').bytes, 35815690 + 1936861);
    });

    test('download: SHA-256 checked .gz from the server → unpacked + marker; VAD kept while another language needs it', () async {
      final dir = Directory.systemTemp.createTempSync('asrdl');
      final raw = {for (final f in [asrVad, ...asrModels.values]) f.name: utf8.encode('model bytes of ${f.unpacked}')};
      final gz = {for (final e in raw.entries) e.key: gzip.encode(e.value)};
      final sha = {for (final e in gz.entries) e.key: sha256.convert(e.value).toString()};
      final urls = <String>[];
      // files whose pinned SHA is replaced by the fake's (the real ones are 36 MB)
      AsrModelFile fake(AsrModelFile f) => AsrModelFile(f.name, gz[f.name]!.length, sha[f.name]!);
      final store = AsrModelStore(
        dir: () async => dir.path,
        baseUrl: () => 'https://cn.example/',
        fetch: (url, out, s, progress) async {
          urls.add(url);
          final name = url.split('/').last;
          out.writeAsBytesSync(gz[name]!);
          if (sha256.convert(out.readAsBytesSync()).toString() != s) {
            out.deleteSync();
            throw const FileSystemException('SHA256');
          }
          progress(1);
        },
      );
      final fa = fake(asrModels['fa']!), ja = fake(asrModels['ja']!), vad = fake(asrVad);
      await store.download(fa, (_) {});
      await store.download(vad, (_) {});
      await store.download(ja, (_) {});
      expect(urls, ['https://cn.example/v1/asr/model/fa.tzf.gz', 'https://cn.example/v1/asr/model/silero_vad.onnx.gz', 'https://cn.example/v1/asr/model/ja.tzf.gz']);
      expect(File(p.join(dir.path, 'fa.tzf')).readAsStringSync(), 'model bytes of fa.tzf');
      expect(await store.installed(fa), isTrue);
      expect(dir.listSync().where((e) => e.path.endsWith('.part')), isEmpty);
      // a wrong SHA leaves nothing behind
      final bad = AsrModelFile('ja.tzf.gz', 1, '0' * 64);
      await expectLater(store.download(bad, (_) {}), throwsA(isA<FileSystemException>()));
      // remove fa: VAD stays (ja still installed); remove ja, then the VAD goes too
      await store.remove(fa);
      await store.remove(vad);
      expect(File(p.join(dir.path, 'silero_vad.onnx')).existsSync(), isTrue);
      await store.remove(ja);
      await store.remove(vad);
      expect(File(p.join(dir.path, 'silero_vad.onnx')).existsSync(), isFalse);
      // no server address → a clear message, nothing fetched
      final none = AsrModelStore(dir: () async => dir.path, baseUrl: () => '', fetch: (a, b, c, d) async => fail('fetched'));
      await expectLater(none.download(fa, (_) {}), throwsA(isA<FileSystemException>()));
    });

    test('Linux uses TinyASR by default; declined download → nothing recorded, no error', () async {
      debugHostOs = 'linux';
      addTearDown(() => debugHostOs = null);
      expect(defaultSpeechInput, isA<TinyAsrSpeechInput>());
      debugHostOs = 'android';
      expect(defaultSpeechInput, isA<DeviceSpeechInput>());
      debugHostOs = 'linux';

      final mic = _FakeMic(Uint8List(0));
      final dir = Directory.systemTemp.createTempSync('asrno');
      final s = TinyAsrSpeechInput(mic: mic, store: AsrModelStore(dir: () async => dir.path), bundled: () => true);
      String? asked;
      TinyAsrSpeechInput.askDownload = (l) async {
        asked = l;
        return false;
      };
      addTearDown(() => TinyAsrSpeechInput.askDownload = null);
      expect(await s.supports('fa'), isTrue);
      expect(await s.supports('en'), isFalse);
      final r = await s.listen('ja');
      expect(asked, 'ja');
      expect(r.outcome, SttOutcome.cancelled);
      expect(mic.stopped, isFalse); // the microphone never opened
      // a build without the library: unavailable (the hint tells how to get it)
      final nolib = TinyAsrSpeechInput(mic: mic, store: AsrModelStore(dir: () async => dir.path), bundled: () => false);
      expect((await nolib.listen('fa')).outcome, SttOutcome.unavailable);
      expect(sttInstallHintFa('fa'), contains('TinyASR'));
    });
  });

  group('native (CN_TINYASR_LIB + CN_TINYASR_MODELS)', () {
    test('library version 10, both models load, the fixtures are recognized (whole file + live session)', () {
      final lib = TinyAsrLib.open(_lib);
      expect(lib.version, 10);
      final want = {'fa': ['سلام', 'امروز', 'هوا', 'خوب'], 'ja': ['今日', '天気']};
      for (final lang in ['fa', 'ja']) {
        final m = lib.load(p.join(_models, '$lang.tzf'), p.join(_models, 'silero_vad.onnx'));
        expect(m.languages, contains(lang));
        final pcm = readWav16kMono(_fixture(lang));
        final text = joinAsrWords(m.transcribe(pcm, lang), lang);
        // ignore: avoid_print
        print('CN-PROOF tinyasr $lang file: $text');
        for (final w in want[lang]!) {
          expect(text, contains(w), reason: '$lang: $text');
        }
        final s = m.session(lang);
        final live = <AsrWord>[];
        for (var i = 0; i < pcm.length; i += 1600) {
          live.addAll(s.push(Float32List.sublistView(pcm, i, (i + 1600).clamp(0, pcm.length))).committed);
        }
        live.addAll(s.finish().committed);
        final lt = joinAsrWords(live, lang);
        // ignore: avoid_print
        print('CN-PROOF tinyasr $lang live: $lt');
        expect(lt, contains(want[lang]!.last));
        s.dispose();
        m.dispose();
      }
      expect(() => lib.load('/nonexistent.tzf', p.join(_models, 'silero_vad.onnx')), throwsA(isA<TinyAsrException>()));
    }, skip: _native ? false : 'needs CN_TINYASR_LIB + CN_TINYASR_MODELS (CI)');

    test('TinyAsrSpeechInput: microphone stream → worker isolate → text (fa, ja), and a pronunciation-lab WAV', () async {
      final store = _storeOver(_models);
      for (final lang in ['fa', 'ja']) {
        final mic = _FakeMic(_pcmOf(_fixture(lang)));
        final s = TinyAsrSpeechInput(mic: mic, store: store, libPath: _lib, bundled: () => true);
        final partials = <String>[];
        final r = await s.listen(lang, onPartial: partials.add);
        // ignore: avoid_print
        print('CN-PROOF tinyasr $lang mic: ${r.outcome} ${r.text}');
        expect(r.outcome, SttOutcome.text);
        expect(r.onDevice, isTrue);
        expect(r.text, contains(lang == 'fa' ? 'هوا' : '天気'));
        expect(r.text, isNot(endsWith('。.')));
        expect(partials, isNotEmpty);
        expect(mic.stopped, isTrue);
        final tmp = File(p.join(Directory.systemTemp.createTempSync('take').path, 'take.wav'))..writeAsBytesSync(_fixture(lang));
        final f = await s.recognizeWav(tmp.path, lang);
        expect(f.outcome, SttOutcome.text);
        expect(f.text, contains(lang == 'fa' ? 'خوب' : '天気'));
        s.unload();
      }
    }, timeout: const Timeout(Duration(minutes: 4)), skip: _native ? false : 'needs CN_TINYASR_LIB + CN_TINYASR_MODELS (CI)');
  });
}
