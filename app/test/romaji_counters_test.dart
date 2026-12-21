// Number + counter module (romaji_core.dart: _numeralKana, _clockReading, counterTailKana, _numberCounter)
// and the other fixes of 2026-12-21 (三回薬, 三日間, 人気, 愛で, several ambiguous words per token).
import 'package:crimson_noir/romaji/romaji_core.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final engine = RomajiEngine.instance;
  setUpAll(() async {
    engine.useWorker = false;
    await engine.warmUp();
  });
  Future<String> r(String ja) async => (await engine.convert(ja)).romaji;

  group('clock: 時 and 分', () {
    const cases = {
      '２時': 'niji', '2時': 'niji', '二時': 'niji', '四時': 'yoji', '七時': 'shichiji', '九時': 'kuji', '十二時': 'jūniji',
      '十五分': 'jūgofun', '15分': 'jūgofun', '一分': 'ippun/ichibu', '三分': 'sanpun', '六分': 'roppun', '十分間': 'juppunkan',
      '三十分': 'sanjuppun', '二十分間': 'nijuppunkan', '四分間': 'yonpunkan',
    };
    cases.forEach((ja, want) => test('$ja = $want', () async => expect(await r(ja), want)));
    test('五分 keeps gobu (half) as a second candidate', () async => expect(await r('五分'), 'gofun/gobu'));
  });

  group('numbers with their own sound changes', () {
    const cases = {
      '八千円': "hassen'en", '三千円': "sanzen'en", '二千円': "nisen'en", '六百円': 'roppyakuen', '四円': 'yoen',
      '三百人': 'sanbyakunin', '二十一人': 'nijūichinin', '二十三人': 'nijūsannin',
    };
    cases.forEach((ja, want) => test('$ja = $want', () async => expect(await r(ja), want)));
  });

  group('counters: rendaku and sokuon', () {
    const cases = {
      '一本': 'ippon', '三本': 'sanbon', '六本': 'roppon', '八本': 'happon', '十本': 'juppon', '二十三本': 'nijūsanbon',
      '一匹': 'ippiki', '三匹': 'sanbiki', '八匹': 'happiki', '二十匹': 'nijuppiki',
      '一杯': 'ippai', '三杯': 'sanbai', '三十杯': 'sanjuppai',
      '一回': 'ikkai', '六回': 'rokkai', '三階': 'sangai', '三個': 'sanko', '一ヶ月': 'ikkagetsu',
      '一冊': 'issatsu', '六冊': 'rokusatsu', '十八歳': 'jūhassai', '二十歳': 'hatachi',
      '十二枚': 'jūnimai', '四時間': 'yojikan', '二十四日': 'nijūyokka', '二十日': 'hatsuka',
      '三日間': 'mikkakan', '十日間': 'tōkakan', '一日間': 'ichinichikan',
    };
    cases.forEach((ja, want) => test('$ja = $want', () async => expect(await r(ja), want)));
    test('module tail table', () {
      expect(counterTailKana('三', '本'), 'さんぼん');
      expect(counterTailKana('十', '回'), 'じゅっかい');
      expect(counterTailKana('四', '年'), 'よねん');
      expect(counterTailKana('三', '足'), 'さんぞく');
    });
    test('Arabic numbers of 1000+ stay digits', () async => expect(await r('2026年'), '2026 nen'));
  });

  group('known errors', () {
    test('三回薬 = sankai kusuri', () async => expect(await r('一日に三回薬を飲む。'), 'ichinichi/tsuitachi ni sankai kusuri o nomu.'));
    test('人気: both candidates', () async {
      final t = (await engine.convert('人気のない道。')).tokens.first;
      expect(t.candidates.map((c) => c.romaji).toList(), ['ninki', 'hitoke']);
    });
    test('愛で: verb mede vs noun + de', () async {
      expect(await r('花を愛でる'), 'hana o mederu');
      expect(await r('愛で結ばれる'), 'ai de musubareru');
    });
  });
}
