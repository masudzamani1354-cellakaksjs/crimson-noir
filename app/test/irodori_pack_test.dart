// Irodori-TTS clip pack: published data is complete (real SHA-256 + size), the download is SHA-checked and
// unpacked into its own folder (VOICEVOX files untouched), the clip index carries karaoke timings, and the
// engine plays an Irodori clip for a fixed line, while free text / a missing clip goes to the regular chain with
// a Persian notice and the «جایگزین» label (never a silent switch).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/irodori_pack.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/speak.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakeTts, tone;

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> setVolume(double volume) async {}
  final played = <String>[];
  final _pos = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  @override
  Stream<Duration> get onPositionChanged => _pos.stream;
  @override
  Stream<void> get onPlayerComplete => _done.stream;
  @override
  Future<void> setPlaybackRate(double playbackRate) async {}
  @override
  Future<void> play(Source source, {double? volume, double? balance, AudioContext? ctx, Duration? position, PlayerMode? mode}) async {
    played.add(source is DeviceFileSource ? source.path : source is AssetSource ? 'asset:${source.path}' : '$source');
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

/// A pack tar shaped like gen_pack.py's output: irodori-dialogues/{index.json,stats.json,clips/<id>.ogg}.
List<int> fakePackTar() {
  final a = Archive();
  final index = {
    'dl.cafe_order.00': {
      'file': 'dl.cafe_order.00.ogg',
      'moras': [
        ['い', 120, 220],
        ['ら', 220, 300],
      ],
      'ms': 2400,
      'slot': 'm_young',
      'voice': 'male',
      'emotion': 'happy',
      'status': 'exact',
    },
  };
  void add(String name, List<int> bytes) => a.addFile(ArchiveFile(name, bytes.length, bytes));
  add('irodori-dialogues/index.json', utf8.encode(jsonEncode(index)));
  add('irodori-dialogues/stats.json', utf8.encode('{}'));
  add('irodori-dialogues/clips/dl.cafe_order.00.ogg', List.filled(64, 7));
  return TarEncoder().encode(a);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('cn_irodori');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('published pack entry: real SHA-256, size and the backend path', () {
    final p = packById(irodoriPackId)!;
    expect(p.files.single.kind, PackFileKind.irodoriPack);
    expect(p.files.single.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(p.files.single.bytes, greaterThan(100000));
    expect(p.files.single.url, '/v1/packs/irodori-dialogues');
    expect(IrodoriPackFile.clips, greaterThan(100));
    expect(p.titleFa, contains('Irodori'));
  });

  test('download: SHA-checked fetch, unpacked into its own folder, VOICEVOX files kept; remove deletes only it', () async {
    final vv = File('${tmp.path}/voicevox/models/0.vvm')..createSync(recursive: true);
    vv.writeAsBytesSync([1, 2, 3]);
    final s = IrodoriStore(supportDir: () async => tmp, baseUrl: () => 'https://cn.example.workers.dev/', sha256: 'a' * 64);
    expect(await s.installed(), isFalse);
    String? url, sha;
    await s.download((_) {}, fetch: (u, out, h, progress) async {
      url = u;
      sha = h;
      out.writeAsBytesSync(fakePackTar());
      progress(1);
    });
    expect(url, 'https://cn.example.workers.dev/v1/packs/irodori-dialogues');
    expect(sha, 'a' * 64);
    expect(await s.installed(), isTrue);
    final clips = await s.clips();
    final c = clips['dl.cafe_order.00']!;
    expect(File(c.path).existsSync(), isTrue);
    expect(c.path, startsWith('${tmp.path}/irodori/dialogues/clips/'));
    expect(c.moras.first, ('い', 120, 220));
    expect(c.emotion, 'happy');
    expect(vv.readAsBytesSync(), [1, 2, 3]);
    await s.remove();
    expect(await s.installed(), isFalse);
    expect(vv.existsSync(), isTrue);
  });

  test('a failed SHA check installs nothing', () async {
    final s = IrodoriStore(supportDir: () async => tmp, baseUrl: () => 'https://x.invalid', sha256: 'b' * 64);
    await expectLater(
      s.download((_) {}, fetch: (u, out, h, p) async => throw const FileSystemException('SHA256 فایل دانلودشده درست نیست')),
      throwsA(isA<FileSystemException>()),
    );
    expect(await s.installed(), isFalse);
    expect(Directory('${tmp.path}/irodori/dialogues').existsSync(), isFalse);
  });

  test('no server address: a Persian error, no download', () async {
    final s = IrodoriStore(supportDir: () async => tmp, baseUrl: () => '', sha256: 'c' * 64);
    await expectLater(s.download((_) {}, fetch: (u, o, h, p) async => fail('must not fetch')), throwsA(isA<FileSystemException>()));
  });

  group('engine', () {
    late VoiceCatalog cat;
    setUpAll(() => cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync()));

    Future<(VoiceService, _Player)> make(Map<String, Object> prefs, {bool installed = true}) async {
      SharedPreferences.setMockInitialValues(prefs);
      final player = _Player();
      final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: player, tts: FakeTts())
        ..deviceSynthOverride = ((t, s, e, r) async => VvResult(tone(), const [('ア', 0, 100)]));
      vs.irodori = IrodoriStore(supportDir: () async => tmp, baseUrl: () => 'https://x', sha256: 'd' * 64);
      if (installed) await vs.irodori.download((_) {}, fetch: (u, out, h, p) async => out.writeAsBytesSync(fakePackTar()));
      return (vs, player);
    }

    test('engine «Irodori» on a voice: its clip plays with the pack\'s karaoke timings', () async {
      final (vs, player) = await make({'voice.engine.m_young': VoiceEngine.irodori.index});
      await vs.speak(SpeakRequest('いらっしゃいませ！ご注文はお決まりですか？', clipId: 'dl.cafe_order.00', voice: const VoiceSelection(slot: 'm_young'), character: true));
      expect(vs.state.value.engine, 'irodori');
      expect(vs.state.value.fallback, isFalse);
      expect(vs.state.value.notice, isNull);
      expect(vs.state.value.moras.first, ('い', 120, 220));
      expect(player.played.single, endsWith('irodori/dialogues/clips/dl.cafe_order.00.ogg'));
      expect(engineLabelFa('irodori'), 'Irodori');
    });

    test('app-wide «گفت‌وگوها با Irodori» plays the clip whatever the character\'s engine is', () async {
      final (vs, _) = await make({'voice.irodori.dialogues': true});
      await vs.speak(SpeakRequest('いらっしゃいませ！ご注文はお決まりですか？', clipId: 'dl.cafe_order.00', voice: const VoiceSelection(slot: 'm_young'), character: true));
      expect(vs.state.value.engine, 'irodori');
    });

    test('free text with engine Irodori: the whole text on the regular engine, Persian notice + «جایگزین»', () async {
      final (vs, _) = await make({'voice.engine.f_young': VoiceEngine.irodori.index, 'voice.ondevice': true});
      await vs.speak(SpeakRequest('自由なテキストです', voice: const VoiceSelection(slot: 'f_young')));
      expect(vs.state.value.engine, isNot('irodori'));
      expect(vs.state.value.fallback, isTrue);
      expect(vs.state.value.notice, contains('Irodori'));
      expect(engineLabelFa(vs.state.value.engine, fallback: vs.state.value.fallback), contains('جایگزین'));
    });

    test('pack not installed: says so in Persian, plays with the regular engine', () async {
      final (vs, _) = await make({'voice.irodori.dialogues': true}, installed: false);
      await vs.speak(SpeakRequest('いらっしゃいませ！ご注文はお決まりですか？', clipId: 'dl.cafe_order.00', voice: const VoiceSelection(slot: 'm_young'), character: true));
      expect(vs.state.value.engine, isNot('irodori'));
      expect(vs.state.value.notice, contains('نصب نیست'));
      expect(vs.state.value.fallback, isTrue);
    });

    test('engine index is stable (stored by index): new engine appended at the end', () {
      expect(VoiceEngine.values.last, VoiceEngine.irodori);
      expect(VoiceEngine.phone.index, 4);
      expect(VoiceEngine.irodori.fa, contains('Irodori'));
    });
  });
}
