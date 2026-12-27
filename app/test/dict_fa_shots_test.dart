// Screenshots of the dictionary with the offline Persian glosses («معنی فارسی واژه‌نامه»): search list and entry
// page, phone (393×851) and desktop (1440×900), light and dark, with the real dict.sqlite.gz built by
// data/build_assets.sh (Persian from data/dict_fa.lock.json). Skipped unless CN_SCREENSHOTS=1.
//   CN_SCREENSHOTS=1 CN_SHOTS_DIR=build/dict_fa_shots flutter test test/dict_fa_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dict_widgets.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> _frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/dict_fa_shots';
  var faCount = 0;

  setUpAll(() async {
    if (!on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/workspace/tools/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    final d = Directory.systemTemp.createTempSync('cn_dictfa_shots');
    final f = File('${d.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(File('assets/db/dict.sqlite.gz').readAsBytesSync()));
    final db = DictDb.openFile(f.path);
    DictDb.debugUse(db);
    faCount = db.faGlossCount;
    Directory(dir).createSync(recursive: true);
  });
  setUp(() => UserStore.debugUse(UserStore.inMemory()));
  tearDown(() => ThemeController.I.debugReset());

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> run(WidgetTester t, {required bool desktop, required bool dark}) async {
    final size = desktop ? const Size(1440, 900) : const Size(393, 851);
    final dpr = desktop ? 1.0 : 2.0;
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    if (!desktop) {
      t.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
      t.view.padding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    }
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv(prefs: {'theme_dark': dark}));
    ThemeController.I.debugReset(dark: dark);
    final tag = '${desktop ? 'desktop' : 'phone'}_${dark ? 'dark' : 'light'}';
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: '/dictionary')));
    await _frames(t, 30);
    // Japanese search: 猫 → Persian first, English beside / under
    await t.enterText(find.byKey(const Key('dict-search')), '猫');
    await _frames(t, 20);
    await save(t, '${tag}_1_search_neko');
    // Persian search over the offline glosses
    await t.enterText(find.byKey(const Key('dict-search')), 'گربه');
    await _frames(t, 20);
    await save(t, '${tag}_2_search_fa_gorbe');
    // entry page of 取る (many senses)
    await t.enterText(find.byKey(const Key('dict-search')), '取る');
    await _frames(t, 20);
    final first = find.byType(EntryTile);
    if (first.evaluate().isNotEmpty) {
      await t.tap(first.first, warnIfMissed: false);
      await _frames(t, 30);
    }
    await save(t, '${tag}_3_entry_toru');
  }

  for (final desktop in [false, true]) {
    for (final dark in [false, true]) {
      testWidgets('dict-fa ${desktop ? 'desktop' : 'phone'} ${dark ? 'dark' : 'light'}', (t) async {
        expect(faCount, greaterThan(0), reason: 'dict.sqlite.gz has no Persian glosses (data/dict_fa.lock.json)');
        await run(t, desktop: desktop, dark: dark);
      }, skip: !on);
    }
  }
}
