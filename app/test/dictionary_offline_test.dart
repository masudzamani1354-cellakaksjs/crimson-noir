// The dictionary works with no network at all: an API client that throws on every call, the
// device offline (no VPN). Lookups, readings, romaji, kanji with Persian meanings and cached
// reading choices all come from the local SQLite; online extras fail quietly with a small notice.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/services.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dictionary_screen.dart';
import 'package:crimson_noir/features/dictionary/entry_detail_screen.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/readings/reading_resolver.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'helpers.dart';

/// Every call fails as if there were no network (and counts the attempts).
class ThrowingApi extends FakeApi {
  int calls = 0;
  @override
  Future<TranslationResult> translate(TranslateRequest req, {CancelToken? cancelToken}) async {
    calls++;
    throw const SocketException('Network is unreachable');
  }

  @override
  Future<Map<String, dynamic>> explainWord(String word, {String? reading, Map<String, dynamic>? entry}) async {
    calls++;
    throw ApiException(ApiErrorKind.offline);
  }
}

class _TempPaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _TempPaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

Future<void> frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Widget wrap(Widget child) => MaterialApp(
  theme: CNTheme.dark(),
  home: Directionality(textDirection: TextDirection.rtl, child: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  late UserStore user;
  late ThrowingApi api;
  late String sqlitePath;

  setUpAll(() {
    RomajiEngine.instance.useWorker = false;
    if (skip != false) return;
    final dir = Directory.systemTemp.createTempSync('cn_offline');
    sqlitePath = '${dir.path}/dict.sqlite';
    File(sqlitePath).writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(sqlitePath));
    user = UserStore.inMemory();
    UserStore.debugUse(user);
  });

  Future<void> offline(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final env = await buildTestEnv(online: false);
      api = ThrowingApi();
      AppServices.instance = AppServices(
        settings: env.services.settings,
        db: env.services.db,
        connectivity: env.services.connectivity,
        api: api,
        queue: env.services.queue,
      );
    });
    expect(AppServices.I.connectivity.deviceOnline, isFalse);
  }

  group('offline dictionary', () {
    test('first run unpacks the bundled dict.sqlite.gz with no network, and re-unpacks a broken file', () async {
      final dir = Directory.systemTemp.createTempSync('cn_unpack');
      PathProviderPlatform.instance = _TempPaths(dir.path);
      final fresh = DictDb.fresh();
      expect(await fresh.open(), isTrue, reason: fresh.error);
      expect(fresh.status.value, DictStatus.ready);
      expect(fresh.searchJapanese('学校'), isNotEmpty);
      expect(fresh.kanji('山')!.meaningsFa, isNotEmpty);
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.sqlite')).toList();
      expect(files, hasLength(1));
      // an interrupted earlier run left garbage: it is detected and extracted again
      fresh.db.close();
      files.single.writeAsStringSync('not a database');
      final again = DictDb.fresh();
      expect(await again.open(), isTrue, reason: again.error);
      expect(again.searchJapanese('学校'), isNotEmpty);
    });

    testWidgets('romaji, Japanese and English lookups; entry shows readings + romaji, no network wait', (t) async {
      await offline(t);
      await t.pumpWidget(wrap(const DictionaryScreen()));
      await frames(t);
      await t.enterText(find.byKey(const Key('dict-search')), 'gakkou');
      await frames(t, 5);
      expect(find.text('学校'), findsWidgets);
      await t.enterText(find.byKey(const Key('dict-search')), '食べる');
      await frames(t, 5);
      expect(find.text('食べる'), findsWidgets);
      await t.enterText(find.byKey(const Key('dict-search')), 'to eat');
      await frames(t, 5);
      expect(find.textContaining('از معنی انگلیسی'), findsOneWidget);

      await t.pumpWidget(wrap(EntryDetailScreen(entryId: DictDb.instance.searchJapanese('学校').first.id)));
      await frames(t, 20);
      expect(find.text('がっこう'), findsWidgets);
      expect(find.textContaining('gakk'), findsWidgets);
      expect(api.calls, 0, reason: 'offline: the entry page must not call the server');
      // with the bundled Persian glosses (dict_fa) the button offers the AI explanation instead
      final gakkou = DictDb.instance.entry(DictDb.instance.searchJapanese('学校').first.id)!;
      final hasFa = gakkou.hasOfflineFa;
      final anyFa = gakkou.senses.any((s) => s.glossFa != null);
      final faButton = find.text(hasFa ? 'توضیح فارسی هوش مصنوعی' : 'دریافت معنی فارسی');
      expect(faButton, findsOneWidget);
      // pressing it offline gives a small notice, not an error page
      await t.ensureVisible(faButton);
      await t.tap(faButton);
      await frames(t, 5);
      expect(find.byKey(const Key('entry-net-note')), findsOneWidget);
      expect(find.text(anyFa ? 'معانی (فارسی، با انگلیسی JMdict)' : 'معانی (JMdict، انگلیسی)'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('Persian query finds kanji by Persian meaning offline; AI extra fails quietly', (t) async {
      await offline(t);
      // a cached AI Persian meaning from an earlier online session
      final id = DictDb.instance.searchJapanese('学校').first.id;
      user.cachePersian(id, {
        'senses': [
          {'sense_index': 0, 'meanings_fa': ['مدرسه']},
        ],
      });
      // a cached reading choice / reading gloss
      final rr = ReadingResolver.inMemory();
      ReadingResolver.debugUse(rr);
      rr.storeGloss('生物', 'せいぶつ', 'موجود زنده');

      await t.pumpWidget(wrap(const DictionaryScreen()));
      await frames(t);
      await t.enterText(find.byKey(const Key('dict-search')), 'مدرسه');
      await frames(t, 5);
      expect(find.text('学校'), findsWidgets, reason: 'cached Persian meaning is searchable offline');
      await t.enterText(find.byKey(const Key('dict-search')), 'کوه');
      await frames(t, 5);
      expect(find.text('山'), findsWidgets, reason: 'kanji Persian meanings come from the local SQLite');
      await t.enterText(find.byKey(const Key('dict-search')), 'موجود زنده');
      await frames(t, 5);
      expect(find.text('生物'), findsWidgets);

      await t.tap(find.byKey(const Key('dict-ai-search')));
      await frames(t, 5);
      expect(find.byKey(const Key('dict-net-note')), findsOneWidget);
      expect(find.text('生物'), findsWidgets, reason: 'local results stay when the AI extra fails');
      ReadingResolver.debugUse(null);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }, skip: skip);
}
