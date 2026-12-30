// In-app updater, end to end through the real app (splash → router → update card → download → SHA-256 →
// Android installer intent), with the server answer, the download (Dio adapter) and the installer channel mocked:
//   • newer build → blocking card after the intro, every route stays on /update, back blocked, download verified,
//     installer opened with the verified file; ja side shows the Japanese changelog
//   • broken download (wrong bytes) → checksum message, bad file deleted, the next try downloads clean
//   • dropped connection → «ادامه‌ی دانلود» resumes with Range from the bytes already saved
//   • installs not allowed yet → permission message; back in the app → installer opened again
//   • offline / timeout / same build / server says nothing → the app opens normally (Home), nothing locked
import 'dart:async';
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/splash_screen.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/update/app_update.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

final _apk = Uint8List.fromList(List<int>.generate(48 * 1024, (i) => (i * 31 + 7) % 256));
final _sha = sha256.convert(_apk).toString();

Map<String, Object?> _latest({int build = 35}) => {
      'build': build,
      'version': '1.1.1',
      'commit': 'newcommit',
      'changelog_fa': ['رفع اشکال‌ها'],
      'changelog_ja': ['不具合の修正'],
      'apks': {
        'arm64-v8a': {'name': 'crimson-noir-arm64-v8a.apk', 'size': _apk.length, 'sha256': _sha, 'path': '/v1/app/apk/arm64-v8a'},
        'universal': {'name': 'crimson-noir-universal.apk', 'size': _apk.length, 'sha256': _sha, 'path': '/v1/app/apk/universal'},
      },
    };

/// Serves the APK (or junk), honours Range, can drop the connection half way.
class _Server implements HttpClientAdapter {
  final urls = <String>[];
  final ranges = <String?>[];
  bool junk = false;
  bool dropOnce = false;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    urls.add(o.uri.toString());
    final range = o.headers['range'] as String?;
    ranges.add(range);
    final data = junk ? Uint8List.fromList(List<int>.filled(_apk.length, 1)) : _apk;
    final start = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
    final rest = data.sublist(start);
    final half = rest.length ~/ 2;
    final drop = dropOnce;
    dropOnce = false;
    final ctrl = StreamController<Uint8List>();
    scheduleMicrotask(() async {
      ctrl.add(rest.sublist(0, half));
      if (drop) {
        ctrl.addError(const SocketException('connection reset'));
      } else {
        ctrl.add(rest.sublist(half));
      }
      await ctrl.close();
    });
    return ResponseBody(ctrl.stream, range == null ? 200 : 206, headers: {
      'content-length': ['${rest.length}'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  late Directory dir;
  late List<MethodCall> calls;
  var installAnswer = 'started';
  final urls = <String>[];

  setUp(() async {
    server = _Server();
    dir = Directory.systemTemp.createTempSync('cn_upd_e2e');
    UpdateDownloader.debugDir = dir;
    UpdateDownloader.debugFactory = () => UpdateDownloader(dio: Dio()..httpClientAdapter = server);
    AppUpdateGate.platformOverride = (android: true, build: 34, commit: 'old');
    AppUpdateGate.pending = null;
    AppUpdateGate.deferred = false;
    SplashGate.introMode = 'short';
    SplashGate.introSound = false;
    // rootBundle caches the logo asset future of an earlier test (its fake-async zone is gone): draw without it
    SplashGate.logoParts = Future<LogoParts?>.value(null);
    calls = [];
    installAnswer = 'started';
    urls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('crimson_noir/update'), (c) async {
      calls.add(c);
      if (c.method == 'install') return installAnswer;
      if (c.method == 'abis') return ['arm64-v8a', 'armeabi-v7a'];
      return null;
    });
  });

  tearDown(() {
    UpdateDownloader.debugDir = null;
    UpdateDownloader.debugFactory = null;
    AppUpdateGate.platformOverride = null;
    AppUpdateGate.fetchJsonOverride = null;
    AppUpdateGate.pending = null;
    AppUpdateGate.deferred = false;
    SplashGate.introMode = null;
    SplashGate.introSound = null;
    SplashGate.logoParts = null;
    AppSideController.I.debugSet(AppSide.fa, chosen: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('crimson_noir/update'), null);
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  String location() => GoRouter.of(rootNavigatorKey.currentContext!).routeInformationProvider.value.uri.path;

  Future<void> until(WidgetTester t, bool Function() ok, {int max = 120}) async {
    for (var i = 0; i < max && !ok(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> launch(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    addTearDown(t.view.reset);
    await t.runAsync(() => buildTestEnv());
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter()));
    // the intro plays (short mode 1.5 s, frame-driven) while the check runs
    await until(t, () => find.byType(SplashScreen).evaluate().isEmpty, max: 200);
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> tapDownload(WidgetTester t) async {
    await t.tap(find.byKey(const Key('update-download')));
    await t.pump(); // the old message goes away first
    await until(t, () => calls.any((c) => c.method == 'install') || find.textContaining('دوباره دانلود کنید').evaluate().isNotEmpty || find.textContaining('دانلود قطع شد').evaluate().isNotEmpty);
    await t.pump();
  }

  testWidgets('newer build: blocking card after the intro → download → SHA-256 → installer intent', (t) async {
    AppUpdateGate.fetchJsonOverride = (url) async {
      urls.add(url);
      return _latest();
    };
    await launch(t);
    expect(urls.single, endsWith('/v1/app/latest'));
    expect(location(), '/update');
    expect(find.byKey(const Key('update-offer')), findsOneWidget);
    expect(find.textContaining('رفع اشکال‌ها'), findsOneWidget);
    expect(find.textContaining('ساخت ۳۵').evaluate().isNotEmpty || find.textContaining('ساخت 35').evaluate().isNotEmpty, isTrue);
    // features locked: any route leads back to the card; Android back cannot leave it
    GoRouter.of(rootNavigatorKey.currentContext!).go('/dictionary');
    await t.pump(const Duration(milliseconds: 300));
    expect(location(), '/update');
    expect(t.widget<PopScope>(find.byType(PopScope).first).canPop, isFalse);

    await tapDownload(t);
    // the server set in Settings (buildTestEnv: https://example.workers.dev), through the Worker, never GitHub
    expect(server.urls.single, 'https://example.workers.dev/v1/app/apk/arm64-v8a');
    final install = calls.where((c) => c.method == 'install').single;
    final path = (install.arguments as Map)['path'] as String;
    expect(path, endsWith('crimson-noir-arm64-v8a.apk'));
    expect(sha256.convert(File(path).readAsBytesSync()).toString(), _sha);
    expect(File('$path.part').existsSync(), isFalse);
    expect(find.textContaining('نصب‌کننده باز شد'), findsOneWidget);
    expect(find.text('باز کردن دوباره‌ی نصب‌کننده'), findsOneWidget);
    // the reopen button hands the same verified file over again
    await t.tap(find.text('باز کردن دوباره‌ی نصب‌کننده'));
    await until(t, () => calls.where((c) => c.method == 'install').length == 2);
    expect(calls.where((c) => c.method == 'install').length, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('Japanese side: Japanese card and changelog', (t) async {
    AppSideController.I.debugSet(AppSide.ja, chosen: true);
    AppUpdateGate.fetchJsonOverride = (url) async => _latest();
    await launch(t);
    expect(location(), '/update');
    expect(find.textContaining('不具合の修正'), findsOneWidget);
    expect(find.textContaining('رفع اشکال‌ها'), findsNothing);
    expect(find.text('ダウンロードしてインストール'), findsOneWidget);
  });

  testWidgets('broken download → checksum message, file deleted; next try downloads clean and installs', (t) async {
    AppUpdateGate.fetchJsonOverride = (url) async => _latest();
    await launch(t);
    server.junk = true;
    await tapDownload(t);
    expect(find.textContaining('دوباره دانلود کنید'), findsOneWidget);
    expect(calls.where((c) => c.method == 'install'), isEmpty);
    expect(dir.listSync().whereType<File>(), isEmpty);
    expect(find.text('ادامه‌ی دانلود'), findsOneWidget);
    server.junk = false;
    await tapDownload(t);
    expect(server.ranges.last, isNull); // started over, not resumed from junk
    expect(calls.where((c) => c.method == 'install').length, 1);
  });

  testWidgets('dropped connection → resume with Range from the saved bytes', (t) async {
    AppUpdateGate.fetchJsonOverride = (url) async => _latest();
    await launch(t);
    server.dropOnce = true;
    await tapDownload(t);
    expect(find.textContaining('دانلود قطع شد'), findsOneWidget);
    final part = File('${dir.path}/crimson-noir-arm64-v8a.apk.part');
    expect(part.existsSync(), isTrue);
    final have = part.lengthSync();
    expect(have, greaterThan(0));
    await t.tap(find.text('ادامه‌ی دانلود'));
    await until(t, () => calls.any((c) => c.method == 'install'));
    expect(server.ranges.last, 'bytes=$have-');
    final path = (calls.firstWhere((c) => c.method == 'install').arguments as Map)['path'] as String;
    expect(sha256.convert(File(path).readAsBytesSync()).toString(), _sha);
  });

  testWidgets('installs from this app not allowed yet → message; back in the app → installer again', (t) async {
    AppUpdateGate.fetchJsonOverride = (url) async => _latest();
    await launch(t);
    installAnswer = 'need_permission';
    await tapDownload(t);
    expect(find.textContaining('اجازه‌ی نصب'), findsOneWidget);
    installAnswer = 'started';
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await until(t, () => calls.where((c) => c.method == 'install').length == 2);
    expect(calls.where((c) => c.method == 'install').length, 2);
    await t.pump();
    expect(find.textContaining('نصب‌کننده باز شد'), findsOneWidget);
  });

  for (final (name, answer) in <(String, Future<Object?> Function(String))>[
    ('offline (no network)', (u) async => throw const SocketException('Failed host lookup')),
    ('server error', (u) async => throw StateError('500')),
    ('same build', (u) async => _latest(build: 34)),
    ('older build on the server', (u) async => _latest(build: 30)),
    ('server has no build yet', (u) async => {'build': null}),
    ('timeout (no answer)', (u) => Completer<Object?>().future),
  ]) {
    testWidgets('$name → the app opens normally', (t) async {
      AppUpdateGate.fetchJsonOverride = answer;
      await launch(t);
      if (find.byType(SplashScreen).evaluate().isNotEmpty) {
        // the check gives up after 6 s
        await t.pump(const Duration(seconds: 7));
        await until(t, () => find.byType(SplashScreen).evaluate().isEmpty, max: 100);
      }
      expect(location(), '/');
      expect(find.byKey(const Key('update-screen')), findsNothing);
      expect(AppUpdateGate.locked, isFalse);
      GoRouter.of(rootNavigatorKey.currentContext!).go('/dictionary');
      await t.pump(const Duration(milliseconds: 300));
      expect(location(), '/dictionary');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('local / branch build (CN_BUILD 0) never asks', (t) async {
    AppUpdateGate.platformOverride = (android: true, build: 0, commit: '');
    AppUpdateGate.fetchJsonOverride = (url) async {
      urls.add(url);
      return _latest();
    };
    await launch(t);
    expect(urls, isEmpty);
    expect(location(), '/');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
