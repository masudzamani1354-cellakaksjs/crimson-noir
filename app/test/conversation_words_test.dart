// Dictionary inside «مکالمه» (conversation_words.dart): tap a word of a bubble → card with the confirmed reading,
// Persian meaning first (offline gloss, else AI labelled «ترجمه‌ی ماشینی»), play, add to flashcards. The
// Japanese-speaker side gets the same for Persian words, explained in Japanese.
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/voice/conversation_words.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dict_fa_test.dart' show faDict;

Future<void> frames(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late DictDb db;
  setUpAll(() {
    db = DictDb.openFile(faDict());
    DictDb.debugUse(db);
  });
  setUp(() {
    SrsStore.debugReset();
    SrsStore.inMemory();
  });
  tearDown(() {
    aiMeaning = (_, _) async => null;
    AppSideController.I.debugSet(AppSide.fa);
  });

  group('lookup', () {
    test('Japanese: dictionary form, JMdict reading, offline Persian meaning', () {
      final i = lookupJapanese(db, const ConvWord('食べ', lemma: '食べる', reading: 'タベ'));
      expect(i.headword, '食べる');
      expect(i.reading, 'たべる');
      expect(i.meaning, startsWith('خوردن'));
      expect(i.offline, isTrue);
      expect(i.entryId, 1358280);
    });

    test('Japanese without offline Persian: no meaning (AI fills it), reading still from JMdict', () {
      final i = lookupJapanese(db, const ConvWord('猫舌'));
      expect(i.reading, 'ねこじた');
      expect(i.meaning, isNull);
    });

    test('word outside the dictionary: reading only when the analyzer is sure, never guessed', () {
      expect(lookupJapanese(db, const ConvWord('ほげ', reading: 'ホゲ')).reading, 'ほげ');
      expect(lookupJapanese(db, const ConvWord('謎語', reading: 'ナゾゴ', uncertain: true)).reading, isNull);
      expect(lookupJapanese(db, const ConvWord('謎語')).reading, isNull);
    });

    test('Persian (Japanese side): Japanese equivalents from the Persian glosses', () {
      final i = lookupPersian(db, const ConvWord('گربه'));
      expect(i.equivalents.first.kanji, '猫');
      expect(lookupPersian(db, const ConvWord('ناموجود')).equivalents, isEmpty);
    });

    test('Persian words of a line (ZWNJ kept inside a word)', () {
      expect([for (final w in persianWords('من گربه‌ها را دوست دارم.')) w.surface], ['من', 'گربه‌ها', 'را', 'دوست', 'دارم']);
    });
  });

  Widget card(WordInfo info, String lang) => MaterialApp(
        theme: CNTheme.dark(),
        home: Scaffold(body: WordCard(info: info, lang: lang, sentence: 'ctx')),
      );

  testWidgets('offline meaning card: reading, Persian meaning, offline badge, add to flashcards', (t) async {
    await t.pumpWidget(card(lookupJapanese(db, const ConvWord('食べる', lemma: '食べる')), 'ja'));
    await frames(t);
    expect(find.byKey(const Key('conv-word-reading')), findsOneWidget);
    expect(find.text('たべる'), findsOneWidget);
    expect(find.byKey(const Key('conv-word-offline')), findsOneWidget);
    expect(find.byKey(const Key('conv-word-machine')), findsNothing);
    expect(find.byKey(const Key('conv-word-play')), findsOneWidget);
    await t.tap(find.byKey(const Key('conv-word-add')));
    await frames(t, 3);
    final s = SrsStore.instanceOrNull!;
    expect(s.dueCount(lang: 'ja'), greaterThanOrEqualTo(1));
    expect(find.text('به کارت‌ها اضافه شد'), findsOneWidget);
  });

  testWidgets('no offline gloss → AI meaning labelled «ترجمه‌ی ماشینی»', (t) async {
    aiMeaning = (info, lang) async => 'زبان حساس به غذای داغ';
    await t.pumpWidget(card(lookupJapanese(db, const ConvWord('猫舌')), 'ja'));
    await frames(t);
    expect(find.byKey(const Key('conv-word-machine')), findsOneWidget);
    expect(find.text('ترجمه‌ی ماشینی'), findsOneWidget);
    expect(find.text('زبان حساس به غذای داغ'), findsOneWidget);
  });

  testWidgets('Japanese side, Persian word: Japanese explanation, Japanese labels', (t) async {
    AppSideController.I.debugSet(AppSide.ja);
    await t.pumpWidget(card(lookupPersian(db, const ConvWord('گربه')), 'fa'));
    await frames(t);
    expect(find.byWidgetPredicate((w) => w is RubyLabel && w.plain.contains('猫（ねこ）')), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is RubyLabel && w.plain == 'オフライン辞書（じしょ）'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is RubyLabel && w.plain.contains('単語（たんご）カード')), findsOneWidget);
    aiMeaning = (info, lang) async => '存在しない';
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(card(lookupPersian(db, const ConvWord('ناموجود')), 'fa'));
    await frames(t);
    expect(find.text('機械翻訳'), findsOneWidget);
  });
}
