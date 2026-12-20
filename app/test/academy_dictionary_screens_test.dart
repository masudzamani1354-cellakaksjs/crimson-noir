import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/features/academy/academy_screen.dart';
import 'package:crimson_noir/features/academy/character_detail_screen.dart';
import 'package:crimson_noir/features/academy/stroke_practice_screen.dart';
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dictionary_screen.dart';
import 'package:crimson_noir/features/dictionary/entry_detail_screen.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/vocabulary/vocabulary_screen.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  late UserStore user;

  setUpAll(() {
    RomajiEngine.instance.useWorker = false;
    if (skip != false) return;
    final dir = Directory.systemTemp.createTempSync('cn_dict_ui');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(f.path));
    user = UserStore.inMemory();
    UserStore.debugUse(user);
  });

  void big(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
  }

  testWidgets('hiragana grid shows gojūon, dakuten and yōon', (t) async {
    big(t);
    await t.pumpWidget(wrap(const AcademyScreen(script: 'hiragana')));
    await frames(t);
    expect(find.text('あ'), findsOneWidget);
    expect(find.text('shi'), findsOneWidget);
    await t.scrollUntilVisible(find.text('きゃ'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('kya'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('katakana grid derives katakana', (t) async {
    big(t);
    await t.pumpWidget(wrap(const AcademyScreen(script: 'katakana')));
    await frames(t);
    expect(find.text('ア'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  group('with dictionary', () {
    testWidgets('kanji browser lists N5 and opens detail with readings and words', (t) async {
      big(t);
      await t.pumpWidget(wrap(const AcademyScreen(script: 'kanji')));
      await frames(t);
      expect(find.text('一'), findsWidgets);
      await t.pumpWidget(wrap(const CharacterDetailScreen(character: '学')));
      await frames(t, 30);
      expect(find.text('ガク'), findsWidgets);
      expect(find.text('ترتیب خطوط'), findsOneWidget);
    });

    testWidgets('kanji detail shows ALL Persian meanings and the full English list', (t) async {
      big(t);
      final k = DictDb.instance.kanji('行')!;
      expect(k.meaningsFa.length, greaterThan(4));
      await t.pumpWidget(wrap(const CharacterDetailScreen(character: '行')));
      await frames(t, 30);
      // every Persian meaning is its own numbered item in the detail list (none cut off)
      for (var i = 0; i < k.meaningsFa.length; i++) {
        expect(find.byKey(ValueKey('kanji-fa-$i')), findsOneWidget, reason: k.meaningsFa[i]);
      }
      expect(find.text(k.meanings.join(' · ')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('stroke practice: draw, check, see Persian report', (t) async {
      big(t);
      await t.pumpWidget(wrap(const StrokePracticeScreen(character: '一')));
      await frames(t);
      final canvas = find.byType(PracticeCanvas);
      final box = t.getRect(canvas);
      final g = await t.startGesture(box.centerLeft + Offset(box.width * 0.15, 0));
      for (var k = 1; k <= 20; k++) {
        await g.moveBy(Offset(box.width * 0.035, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await frames(t, 3);
      await t.ensureVisible(find.text('بررسی'));
      await frames(t, 2);
      await t.tap(find.text('بررسی'));
      await frames(t, 15);
      expect(find.text('تعداد'), findsOneWidget);
      expect(find.text('جهت'), findsOneWidget);
      expect(user.bestScore('一'), isNotNull);
    });

    testWidgets('dictionary search by romaji and opening an entry', (t) async {
      big(t);
      await t.pumpWidget(wrap(const DictionaryScreen()));
      await frames(t);
      await t.enterText(find.byKey(const Key('dict-search')), 'gakkou');
      await frames(t, 5);
      expect(find.text('学校'), findsWidgets);
      await t.pumpWidget(wrap(EntryDetailScreen(entryId: DictDb.instance.searchJapanese('学校').first.id)));
      await frames(t, 20);
      expect(find.text('gakkō'), findsWidgets);
      expect(find.text('ترجمه هوش مصنوعی از JMdict'), findsOneWidget);
    });

    testWidgets('vocabulary shows saved words and review banner', (t) async {
      big(t);
      user.setFavorite(DictDb.instance.searchJapanese('学校').first.id, true);
      await t.pumpWidget(wrap(const VocabularyScreen()));
      await frames(t);
      expect(find.text('学校'), findsWidgets);
      expect(find.textContaining('برای مرور آماده است'), findsOneWidget);
    });
  }, skip: skip);
}
