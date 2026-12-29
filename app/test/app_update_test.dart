// In-app updater: version compare, offer decision, offline fallback, SHA-256 check, resumable download, update card.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/features/update/app_update.dart';
import 'package:crimson_noir/features/update/update_screen.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _payload = List<int>.generate(5000, (i) => (i * 7) % 251);
final _sha = sha256.convert(_payload).toString();

Map<String, Object?> _latest({int build = 50, String commit = 'c2'}) => {
      'build': build,
      'version': '1.1.0',
      'commit': commit,
      'changelog_fa': ['به‌روزرسانی درون برنامه'],
      'changelog_ja': ['アプリ内アップデート'],
      'apks': {
        'arm64-v8a': {'name': 'crimson-noir-arm64-v8a.apk', 'size': 5000, 'sha256': _sha, 'path': '/v1/app/apk/arm64-v8a'},
        'universal': {'name': 'crimson-noir-universal.apk', 'size': 9000, 'sha256': _sha, 'path': '/v1/app/apk/universal'},
        'x86_64': {'name': 'crimson-noir-x86_64.apk', 'size': 1, 'sha256': null, 'path': '/v1/app/apk/x86_64'},
      },
      'desktop': {
        'crimson-noir-linux-x64.AppImage': {'name': 'crimson-noir-linux-x64.AppImage', 'size': 7, 'sha256': null, 'path': '/v1/app/file/crimson-noir-linux-x64.AppImage'},
        'crimson-noir-windows-x64-setup.exe': {'name': 'crimson-noir-windows-x64-setup.exe', 'size': 7, 'sha256': null, 'path': '/v1/app/file/crimson-noir-windows-x64-setup.exe'},
      },
    };

void main() {
  tearDown(() {
    AppUpdateGate.pending = null;
    AppUpdateGate.deferred = false;
    AppUpdateGate.fetchJsonOverride = null;
    AppUpdateGate.platformOverride = null;
  });

  group('version compare', () {
    test('newer only when both builds are known and the Release is higher', () {
      expect(isNewerBuild(51, 50), isTrue);
      expect(isNewerBuild(50, 50), isFalse);
      expect(isNewerBuild(49, 50), isFalse);
      expect(isNewerBuild(null, 50), isFalse);
      expect(isNewerBuild(99, 0), isFalse, reason: 'local / branch build is never locked');
    });

    test('Android: offer for the phone ABI with a checksum, else universal; blocking', () {
      final info = UpdateInfo.fromJson(_latest())!;
      final o = decide(info, server: 'https://s', android: true, build: 40, commit: '', abis: ['arm64-v8a', 'armeabi-v7a'])!;
      expect(o.blocking, isTrue);
      expect(o.file.name, 'crimson-noir-arm64-v8a.apk');
      expect(o.url, 'https://s/v1/app/apk/arm64-v8a');
      // x86_64 has no checksum → universal
      expect(decide(info, server: 's', android: true, build: 40, commit: '', abis: ['x86_64'])!.file.key, 'universal');
      expect(decide(info, server: 's', android: true, build: 50, commit: '', abis: ['arm64-v8a']), isNull);
    });

    test('desktop: commit differs → non-blocking offer of the right file', () {
      final info = UpdateInfo.fromJson(_latest())!;
      final w = decide(info, server: 's', android: false, build: 0, commit: 'c1', os: 'windows')!;
      expect(w.blocking, isFalse);
      expect(w.file.name, 'crimson-noir-windows-x64-setup.exe');
      expect(decide(info, server: 's', android: false, build: 0, commit: 'c2'), isNull);
      expect(decide(info, server: 's', android: false, build: 0, commit: ''), isNull);
    });
  });

  group('launch check', () {
    test('newer build → pending + router lock', () async {
      AppUpdateGate.platformOverride = (android: true, build: 40, commit: '');
      AppUpdateGate.fetchJsonOverride = (url) async {
        expect(url, 'https://my.server/v1/app/latest');
        return _latest();
      };
      final o = await AppUpdateGate.check('https://my.server/');
      expect(o, isNotNull);
      expect(AppUpdateGate.locked, isTrue);
    });

    test('offline / server unreachable / timeout → null, app opens normally', () async {
      AppUpdateGate.platformOverride = (android: true, build: 40, commit: '');
      AppUpdateGate.fetchJsonOverride = (url) async => throw const SocketException('no network');
      expect(await AppUpdateGate.check('https://x'), isNull);
      expect(AppUpdateGate.locked, isFalse);
      AppUpdateGate.fetchJsonOverride = (url) async => {'error': 'unavailable'};
      expect(await AppUpdateGate.check('https://x'), isNull);
      expect(AppUpdateGate.locked, isFalse);
    });

    test('local build never asks the server', () async {
      var asked = false;
      AppUpdateGate.platformOverride = (android: true, build: 0, commit: '');
      AppUpdateGate.fetchJsonOverride = (url) async {
        asked = true;
        return _latest();
      };
      expect(await AppUpdateGate.check(null), isNull);
      expect(asked, isFalse);
    });
  });

  group('download', () {
    late HttpServer server;
    late Directory dir;
    final ranges = <String?>[];
    var cutAt = 0; // > 0: the first full response stops after this many bytes (dropped connection)

    setUp(() async {
      ranges.clear();
      dir = await Directory.systemTemp.createTemp('cn_upd');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final range = req.headers.value('range');
        ranges.add(range);
        final res = req.response;
        if (req.uri.path == '/bad') {
          res.add(utf8.encode('not the apk'));
          await res.close();
          return;
        }
        if (range != null) {
          final start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
          res.statusCode = 206;
          res.headers.set('content-range', 'bytes $start-${_payload.length - 1}/${_payload.length}');
          res.contentLength = _payload.length - start;
          res.add(_payload.sublist(start));
          await res.close();
          return;
        }
        if (cutAt > 0) {
          final n = cutAt;
          cutAt = 0;
          res.contentLength = _payload.length;
          res.add(_payload.sublist(0, n));
          await res.flush();
          await res.detachSocket().then((s) => s.destroy());
          return;
        }
        res.contentLength = _payload.length;
        res.add(_payload);
        await res.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    String url(String p) => 'http://127.0.0.1:${server.port}$p';

    test('sha256 check', () async {
      final f = File('${dir.path}/x.bin')..writeAsBytesSync(_payload);
      expect(await fileMatchesSha(f.path, _sha), isTrue);
      expect(await fileMatchesSha(f.path, 'a' * 64), isFalse);
      expect(await fileMatchesSha('${dir.path}/missing', _sha), isFalse);
    });

    test('full download, verified, progress reported', () async {
      final seen = <int>[];
      final p = await UpdateDownloader().download(url: url('/apk'), name: 'a.apk', sha256: _sha, dir: dir, size: _payload.length, onProgress: (x) => seen.add(x.received));
      expect(File(p).readAsBytesSync(), _payload);
      expect(seen.last, _payload.length);
      expect(File('${dir.path}/a.apk.part').existsSync(), isFalse);
    });

    test('dropped connection → the next try resumes with Range from the bytes kept', () async {
      cutAt = 1200;
      final d = UpdateDownloader();
      await expectLater(d.download(url: url('/apk'), name: 'a.apk', sha256: _sha, dir: dir, size: _payload.length), throwsA(anything));
      final kept = File('${dir.path}/a.apk.part').lengthSync();
      expect(kept, greaterThan(0));
      final p = await d.download(url: url('/apk'), name: 'a.apk', sha256: _sha, dir: dir, size: _payload.length);
      expect(ranges.last, 'bytes=$kept-');
      expect(File(p).readAsBytesSync(), _payload);
    });

    test('checksum mismatch → ChecksumMismatch and the bad file is deleted', () async {
      await expectLater(UpdateDownloader().download(url: url('/bad'), name: 'b.apk', sha256: _sha, dir: dir), throwsA(isA<ChecksumMismatch>()));
      expect(File('${dir.path}/b.apk.part').existsSync(), isFalse);
      expect(File('${dir.path}/b.apk').existsSync(), isFalse);
    });

    test('already downloaded and verified → no network', () async {
      File('${dir.path}/a.apk').writeAsBytesSync(_payload);
      await UpdateDownloader().download(url: url('/apk'), name: 'a.apk', sha256: _sha, dir: dir, size: _payload.length);
      expect(ranges, isEmpty);
    });
  });

  testWidgets('update card: changelog of the side, size, download button, back blocked', (tester) async {
    final info = UpdateInfo.fromJson(_latest())!;
    final o = decide(info, server: 'https://s', android: true, build: 40, commit: '', abis: ['arm64-v8a'])!;
    await tester.pumpWidget(MaterialApp(home: UpdateScreen(offer: o)));
    await tester.pump();
    expect(find.textContaining('به‌روزرسانی درون برنامه'), findsOneWidget);
    expect(find.byKey(const Key('update-download')), findsOneWidget);
    final pop = tester.widget<PopScope>(find.byType(PopScope));
    expect(pop.canPop, isFalse);
  });

  test('size label', () {
    expect(sizeLabel(178091561, ja: true), '170 MB');
    expect(sizeLabel(5 * 1024 * 1024 + 300000, ja: false), '۵٫۳ مگابایت');
    expect(sizeLabel(0, ja: true), '');
  });
}
