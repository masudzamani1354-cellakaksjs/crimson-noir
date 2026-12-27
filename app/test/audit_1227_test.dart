// Audit 2026-12-27: device tiers, memory guard, single-flight loads, stale-result guard, the Open JTalk archive
// path-escape guard, academy counts and the clip-index dedupe.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crimson_noir/audio/engines/voicevox_device.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/device_tier.dart';
import 'package:crimson_noir/core/memory_guard.dart';
import 'package:crimson_noir/core/off_main.dart';
import 'package:crimson_noir/features/home/academy_hub_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _CountingBundle extends CachingAssetBundle {
  final asked = <String>[];
  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final s = key.endsWith('index_kana.json') ? '{"a":{"file":"kana/a.wav","moras":[["ア",0,120]],"ms":120,"slot":"f_young"}}' : '{}';
    return ByteData.sublistView(utf8.encode(s));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceTier', () {
    test('≤ 3 GB or the low-RAM flag or Android < 12 → low tier: 2 threads, half caches, lazy voice, 2 models', () {
      for (final t in [
        const DeviceTier(sdkInt: 33, totalMemMb: 2900, cores: 8),
        const DeviceTier(sdkInt: 33, totalMemMb: 6000, lowRamFlag: true, cores: 8),
        const DeviceTier(sdkInt: 29, totalMemMb: 6000, cores: 8),
      ]) {
        expect(t.isLow, isTrue);
        expect(t.engineThreads, 2);
        expect(t.cacheScale, 0.5);
        expect(t.warmUpVoiceAtStart, isFalse);
        expect(t.scaled(160, min: 40), 80);
      }
      expect(const DeviceTier(sdkInt: 33, totalMemMb: 2900).maxLoadedVoiceModels, 2);
      expect(const DeviceTier(sdkInt: 29, totalMemMb: 6000).maxLoadedVoiceModels, 3); // old Android but plenty of RAM
    });

    test('a 4 GB+ phone on Android 12+ is normal: half the cores (≤ 4), full caches, warm-up at start, 3 models', () {
      const t = DeviceTier(sdkInt: 35, totalMemMb: 5600, cores: 8, abis: ['arm64-v8a', 'armeabi-v7a']);
      expect(t.isLow, isFalse);
      expect(t.engineThreads, 4);
      expect(t.scaled(96), 96);
      expect(t.warmUpVoiceAtStart, isTrue);
      expect(t.maxLoadedVoiceModels, 3);
      expect(t.is32BitOnly, isFalse);
      expect(const DeviceTier(abis: ['armeabi-v7a', 'armeabi']).is32BitOnly, isTrue);
    });
  });

  test('MemoryGuard: a memory-pressure signal drops every registered cache, and one failing trimmer does not stop the rest', () {
    final g = MemoryGuard.I;
    var a = 0, b = 0;
    g
      ..register('t-a', () => a++)
      ..register('t-bad', () => throw StateError('x'))
      ..register('t-b', () => b++)
      ..install();
    g.didHaveMemoryPressure();
    expect((a, b), (1, 1));
    g
      ..unregister('t-a')
      ..unregister('t-bad')
      ..unregister('t-b');
  });

  test('SingleFlight shares one load per key and forgets a failure', () async {
    final sf = SingleFlight<String, int>();
    var loads = 0;
    final gate = Completer<int>();
    final x = sf('k', () {
      loads++;
      return gate.future;
    });
    final y = sf('k', () {
      loads++;
      return Future.value(2);
    });
    expect(identical(x, y), isTrue);
    gate.completeError(StateError('boom'));
    await expectLater(x, throwsStateError);
    expect(await sf('k', () async => ++loads), 2);
    expect(sf.isLoading('k'), isFalse);
  });

  test('LatestOnly: only the newest ticket is current (stale keystrokes dropped)', () {
    final l = LatestOnly();
    final t1 = l.next(), t2 = l.next();
    expect(l.isCurrent(t1), isFalse);
    expect(l.isCurrent(t2), isTrue);
  });

  group('Open JTalk archive', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('cn_ojt'));
    tearDown(() => tmp.deleteSync(recursive: true));

    String tgz(Map<String, String> files) {
      final a = Archive();
      files.forEach((n, c) => a.addFile(ArchiveFile(n, c.length, utf8.encode(c))));
      final f = File(p.join(tmp.path, 'dic.tar.gz'))..writeAsBytesSync(GZipEncoder().encode(TarEncoder().encode(a))!);
      return f.path;
    }

    test('unpacks into the dictionary folder', () {
      final dict = p.join(tmp.path, 'dict');
      unpackDictArchive(tgz({'open_jtalk_dic_utf_8-1.11/sys.dic': 'SYS', 'open_jtalk_dic_utf_8-1.11/matrix.bin': 'M'}), dict);
      expect(File(p.join(dict, 'open_jtalk_dic_utf_8-1.11', 'sys.dic')).readAsStringSync(), 'SYS');
    });

    test('an entry that would land outside the folder is refused and nothing is written there', () {
      final dict = p.join(tmp.path, 'dict');
      expect(() => unpackDictArchive(tgz({'ok/sys.dic': 'x', '../../evil.txt': 'pwned'}), dict), throwsA(isA<FileSystemException>()));
      expect(File(p.join(tmp.path, 'evil.txt')).existsSync(), isFalse);
      expect(File(p.join(p.dirname(tmp.path), 'evil.txt')).existsSync(), isFalse);
    });

    test('safeArchivePath', () {
      final root = p.join(tmp.path, 'dict');
      expect(safeArchivePath(root, 'a/b.dic'), p.join(root, 'a', 'b.dic'));
      expect(safeArchivePath(root, 'a/../b.dic'), p.join(root, 'b.dic'));
      for (final bad in ['../x', 'a/../../x', '/etc/passwd', r'..\x', '']) {
        expect(safeArchivePath(root, bad), isNull, reason: bad);
      }
    });
  });

  test('academy counts: numbers and small sample lines only', () {
    final g = jsonEncode({
      'points': [
        {'ready': true, 'examples': [{'id': 'g1', 'ja': '食べる', 'big': 'x' * 1000}, {'id': 'g2', 'ja': '見る'}]},
        {'ready': false, 'examples': [{'id': 'g3', 'ja': '行く'}]},
      ],
    });
    final d = jsonEncode({
      'dialogues': [
        {'lines': [{'id': 'd1', 'ja': 'はい', 'slot': 'f_young', 'emotion': 'happy'}, {'id': 'd2', 'ja': 'いいえ'}]},
      ],
    });
    final c = countAcademyContent(g, d, 'not json');
    expect([c['grammarReady'], c['grammarExamples'], c['dialogues'], c['dialogueLines'], c['phrases'], c['scenarios']], [1, 2, 1, 2, 0, 0]);
    expect(c['grammarSample'], {'ja': '食べる', 'id': 'g1'});
    expect(c['dialogueSample'], {'ja': 'はい', 'id': 'd1', 'slot': 'f_young', 'emotion': 'happy'});
    expect(c['phraseSample'], isNull);
  });

  test('clip indexes: concurrent loads share one pass over the assets', () async {
    final b = _CountingBundle();
    final lib = ClipLibrary();
    await Future.wait([lib.load(b), lib.load(b), lib.load(b)]);
    expect(b.asked.length, 5, reason: 'five index files, read once');
    expect(lib['a']?.asset, 'audio/kana/a.wav');
    await lib.load(b);
    expect(b.asked.length, 5);
  });
}
