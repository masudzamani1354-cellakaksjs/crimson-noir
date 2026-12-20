// Widget tests: every candidate reading is shown; the context choice comes first and highlighted;
// tapping a reading opens ITS meanings; identical meanings say so; offline shows all unresolved.
import 'dart:io';

import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/readings/reading_resolver.dart';
import 'package:crimson_noir/features/readings/reading_widgets.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

class FakeReadingsApi implements ReadingsApi {
  final calls = <Map<String, dynamic>>[];
  String answer = 'なまもの';
  @override
  Future<Map<String, dynamic>> readings(Map<String, dynamic> body) async {
    calls.add(body);
    final results = <Map<String, dynamic>>[];
    for (final it in (body['items'] as List).cast<Map>()) {
      for (final q in (it['queries'] as List).cast<Map>()) {
        final cands = (q['candidates'] as List).cast<Map>().map((c) => c['reading'] as String).toList();
        results.add({
          'id': q['id'],
          'reading': cands.contains(answer) ? answer : cands.first,
          'confidence': 'high',
          'reason_fa': 'یخچال نشان می‌دهد غذاست',
          'gloss_fa': {'なまもの': 'غذای خام', 'せいぶつ': 'موجود زنده'},
        });
      }
    }
    return {'results': results};
  }
}

String tinyDict() {
  final path = '${Directory.systemTemp.createTempSync('cn_reading').path}/d.sqlite';
  final db = sqlite3.open(path);
  db.execute('''
CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER, rank INTEGER, jlpt INTEGER);
CREATE TABLE form(entry_id INTEGER, kind INTEGER, ord INTEGER, text TEXT, info TEXT, pri TEXT, restr TEXT, romaji TEXT);
CREATE TABLE sense(entry_id INTEGER, ord INTEGER, pos TEXT, misc TEXT, field TEXT, dial TEXT, info TEXT, gloss TEXT,
  xref TEXT, ant TEXT, stagk TEXT, stagr TEXT, lsource TEXT);
INSERT INTO entry VALUES(1379430,1,4,NULL),(1379440,0,60,NULL),(1584660,1,5,NULL);
INSERT INTO form VALUES(1379430,0,0,'生物',NULL,'ichi1',NULL,NULL),(1379430,1,0,'せいぶつ',NULL,'ichi1',NULL,'seibutsu'),
  (1379440,0,0,'生物',NULL,'ichi2',NULL,NULL),(1379440,1,0,'なまもの',NULL,'ichi2',NULL,'namamono'),
  (1584660,0,0,'明日',NULL,'ichi1',NULL,NULL),(1584660,1,0,'あした',NULL,'ichi1',NULL,'ashita'),
  (1584660,1,1,'あす',NULL,'ichi1',NULL,'asu'),(1584660,1,2,'みょうにち',NULL,'ichi1',NULL,'myōnichi');
INSERT INTO sense VALUES(1379430,0,'n',NULL,NULL,NULL,NULL,'living thing; organism',NULL,NULL,NULL,NULL,NULL),
  (1379430,1,'n',NULL,NULL,NULL,NULL,'biology',NULL,NULL,NULL,NULL,NULL),
  (1379440,0,'n',NULL,NULL,NULL,NULL,'raw food; perishables',NULL,NULL,NULL,NULL,NULL),
  (1584660,0,'n,adv',NULL,NULL,NULL,NULL,'tomorrow',NULL,NULL,NULL,NULL,NULL),
  (1584660,1,'n,adv',NULL,NULL,NULL,NULL,'near future',NULL,NULL,'明日','あす',NULL);
''');
  db.dispose();
  return path;
}

RomajiResult fakeResult(String ja) {
  if (ja.contains('明日')) {
    return RomajiResult(
      romaji: 'ashita/asu',
      hasUncertain: false,
      tokens: [
        RomajiToken(
          surface: '明日',
          reading: 'アシタ',
          romaji: 'ashita/asu',
          lemma: '明日',
          candidates: [ReadingCand('アシタ', 'ashita', '明日', 'あした'), ReadingCand('アス', 'asu', '明日', 'あす')],
        ),
        RomajiToken(surface: '行く', reading: 'イク', romaji: 'iku', lemma: '行く'),
      ],
    );
  }
  return RomajiResult(
    romaji: 'reizōko no seibutsu/namamono',
    hasUncertain: false,
    tokens: [
      RomajiToken(surface: '冷蔵庫', reading: 'レイゾウコ', romaji: 'reizōko', lemma: '冷蔵庫'),
      RomajiToken(surface: 'の', reading: 'ノ', romaji: 'no', lemma: 'の'),
      RomajiToken(
        surface: '生物',
        reading: 'セイブツ',
        romaji: 'seibutsu/namamono',
        lemma: '生物',
        candidates: [ReadingCand('セイブツ', 'seibutsu', '生物', 'せいぶつ'), ReadingCand('ナマモノ', 'namamono', '生物', 'なまもの')],
      ),
    ],
  );
}

void main() {
  late ReadingResolver res;
  late FakeReadingsApi api;
  var online = true;

  setUpAll(() {
    DictDb.debugUse(DictDb.openFile(tinyDict()));
    UserStore.debugUse(UserStore.inMemory());
  });

  setUp(() {
    RomajiMemo.clear();
    RomajiMemo.converter = (ja) async => fakeResult(ja);
    api = FakeReadingsApi();
    online = true;
    res = ReadingResolver.inMemory()
      ..api = api
      ..isOnline = (() => online);
    ReadingResolver.debugUse(res);
  });

  Widget app(String ja) => MaterialApp(
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: RomajiText(ja, size: 16)),
    ),
  );

  const sentence = '冷蔵庫の生物';

  testWidgets('offline: all candidates are shown, none chosen, nothing asked', (t) async {
    online = false;
    await t.pumpWidget(app(sentence));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('seibutsu'), findsOneWidget);
    expect(find.text('namamono'), findsOneWidget);
    expect(find.text(' · '), findsOneWidget);
    expect(find.textContaining('هیچ‌کدام حدس زده نشده'), findsOneWidget);
    expect(api.calls, isEmpty);
    expect(res.cached(queriesForParagraph(sentence, fakeResult(sentence)).values.single), isNull);
  });

  testWidgets('online: the context choice comes first and highlighted, the rest after it', (t) async {
    await t.pumpWidget(app(sentence));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400)); // debounce → request
    await t.pumpAndSettle();
    expect(api.calls, hasLength(1));
    final item = (api.calls.single['items'] as List).single as Map;
    expect(item['sentence'], sentence);
    final cands = ((item['queries'] as List).single as Map)['candidates'] as List;
    expect(cands.map((c) => (c as Map)['reading']), ['せいぶつ', 'なまもの']);
    expect((cands.last as Map)['glosses'], ['raw food', 'perishables'], reason: 'English JMdict glosses go along for the Persian gloss');
    final chosen = t.getRect(find.text('namamono'));
    final other = t.getRect(find.text('seibutsu'));
    expect(chosen.left, lessThan(other.left), reason: 'chosen reading first');
    final chosenStyle = t.widget<Text>(find.text('namamono')).style!;
    final otherStyle = t.widget<Text>(find.text('seibutsu')).style!;
    expect(otherStyle.fontSize!, lessThan(chosenStyle.fontSize!));
    expect(otherStyle.color, const Color(0xFFD6B87A)); // gold
    expect(find.textContaining('هوش مصنوعی از روی متن انتخاب کرده'), findsOneWidget);
  });

  testWidgets('tapping a reading opens ITS meanings (stagk/entry filtered), Persian labelled AI', (t) async {
    await t.pumpWidget(app(sentence));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('namamono'));
    await t.pumpAndSettle();
    expect(find.text('raw food; perishables'), findsOneWidget);
    expect(find.textContaining('organism'), findsNothing);
    expect(find.text('غذای خام'), findsOneWidget);
    expect(find.text('فارسی · هوش مصنوعی'), findsOneWidget);
    expect(find.textContaining('یخچال'), findsOneWidget); // the reason
    expect(find.text('همه یک معنی دارند'), findsNothing);
    await t.tap(find.byKey(const ValueKey('sheet-chip-セイブツ')));
    await t.pumpAndSettle();
    expect(find.text('living thing; organism'), findsOneWidget);
    expect(find.text('biology'), findsOneWidget);
    expect(find.text('raw food; perishables'), findsNothing);
  });

  testWidgets('readings with the same senses say so; stagr limits a sense to its reading', (t) async {
    online = false;
    await t.pumpWidget(app('明日行く'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('ashita'));
    await t.pumpAndSettle();
    // あす has the extra stagr sense "near future", so they are NOT the same
    expect(find.text('همه یک معنی دارند'), findsNothing);
    expect(find.text('tomorrow'), findsOneWidget);
    expect(find.text('near future'), findsNothing);
    await t.tap(find.byKey(const ValueKey('sheet-chip-アス')));
    await t.pumpAndSettle();
    expect(find.text('near future'), findsOneWidget);
  });

  testWidgets('identical meanings → همه یک معنی دارند', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReadingSheet(
            token: RomajiToken(
              surface: '明日',
              romaji: 'ashita/myōnichi',
              candidates: [ReadingCand('アシタ', 'ashita', '明日', 'あした'), ReadingCand('ミョウニチ', 'myōnichi', '明日', 'みょうにち')],
            ),
            initial: 0,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('همه یک معنی دارند'), findsOneWidget);
  });

  test('translation carries the reading queries; its answers fill the cache (no extra call)', () async {
    final extras = await res.translateExtras(TranslateRequest(text: sentence, direction: TranslateDirection.jaFa));
    final qs = (extras['reading_queries'] as List).cast<Map>();
    expect(qs, hasLength(1));
    expect(qs.single['sentence'], sentence);
    expect(qs.single['surface'], '生物');
    res.absorbTranslation({
      'readings': [
        {'id': qs.single['id'], 'reading': 'なまもの', 'confidence': 'medium', 'reason_fa': 'x', 'gloss_fa': {}},
      ],
    });
    final q = queriesForParagraph(sentence, fakeResult(sentence)).values.single;
    expect(res.cached(q)?.reading, 'ナマモノ');
    expect(api.calls, isEmpty);
    // a non-candidate answer is ignored
    res.absorbTranslation({
      'readings': [
        {'id': qs.single['id'], 'reading': 'いきもの', 'confidence': 'high'},
      ],
    });
    expect(res.cached(q)?.reading, 'ナマモノ');
    expect(await res.translateExtras(TranslateRequest(text: 'سلام', direction: TranslateDirection.faJa)), isEmpty);
  });
}
