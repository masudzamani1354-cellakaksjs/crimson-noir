import 'dart:io';

import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/offline_queue.dart';
import 'package:crimson_noir/core/storage/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('network failure keeps items queued and stops; success drains in order', () async {
    final env = await buildTestEnv();
    final q = env.services.queue;
    await q.enqueue(TranslateRequest(text: 'いち'));
    await q.enqueue(TranslateRequest(text: 'に'));
    expect(q.pendingCount, 2);

    env.api.alwaysFail = ApiErrorKind.serverUnreachable;
    expect(await q.processAll(), 0);
    expect(env.api.translateCalls.length, 1, reason: 'stops at the first network failure');
    expect(q.pendingCount, 2);
    expect(q.items.first.lastErrorKind, 'server_unreachable');

    env.api.alwaysFail = null;
    final done = <String>[];
    final sub = q.completed.listen((c) => done.add(c.request.text));
    expect(await q.processAll(), 2);
    await Future<void>.delayed(Duration.zero);
    expect(done, ['いち', 'に']);
    expect(q.pendingCount, 0);
    expect((await env.services.db.history()).length, 2);
    await sub.cancel();
  });

  test('a non-network error marks only that item failed and continues', () async {
    final env = await buildTestEnv();
    final q = env.services.queue;
    await q.enqueue(TranslateRequest(text: 'A'));
    await q.enqueue(TranslateRequest(text: 'B'));
    env.api.failQueue.add(ApiErrorKind.safetyBlock);
    expect(await q.processAll(), 1);
    expect(q.failedCount, 1);
    expect(q.pendingCount, 0);
    // retry the failed one
    await q.retry(q.items.single.id);
    expect(q.items, isEmpty);
  });

  test('auto-resumes when connectivity returns', () async {
    final env = await buildTestEnv();
    final q = env.services.queue;
    final c = env.services.connectivity;
    c.debugSetDeviceOnline(false);
    expect(c.deviceOnline, isFalse);
    await q.enqueue(TranslateRequest(text: '再開'));
    expect(await q.processAll(), 0, reason: 'nothing is sent while offline');
    expect(env.api.translateCalls, isEmpty);

    c.debugSetDeviceOnline(true);
    // the service waits ~1.5s for a VPN to settle, pings, then fires onBackOnline
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    expect(env.api.translateCalls.map((r) => r.text), ['再開']);
    expect(q.items, isEmpty);
  });

  test('queue survives an app restart, and stuck "sending" items are reset', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('cnq');
    final path = '${dir.path}/q.db';
    var db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    final id = await db.enqueue(TranslateRequest(text: '保存', direction: TranslateDirection.jaFa, wantLiteral: true));
    await db.markPending(id, PendingStatus.sending);
    await db.close();

    db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    final env = await buildTestEnv();
    final q = TranslationQueue(db: db, api: env.api);
    await q.init();
    expect(q.items.single.status, PendingStatus.pending);
    expect(q.items.single.request.text, '保存');
    expect(q.items.single.request.wantLiteral, isTrue);
    expect(await q.processAll(), 1);
    expect(env.api.translateCalls.single.direction, TranslateDirection.jaFa);
    await db.close();
    await dir.delete(recursive: true);
  });

  test('analysis cache round-trip', () async {
    final env = await buildTestEnv();
    final db = env.services.db;
    expect(await db.cachedAnalysis('文。'), isNull);
    final a = await env.api.analyze('文。');
    await db.cacheAnalysis('文。', null, a);
    final c = await db.cachedAnalysis('文。');
    expect(c!.words.single.surface, 'こんにちは');
    expect(await db.clearAnalysisCache(), 1);
  });
}
