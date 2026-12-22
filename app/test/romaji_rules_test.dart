// Certain reading rules, morpheme boundaries and the ambiguity table of the romaji engine.
// Every rule the engine applies on its own is pinned here; everything else stays ambiguous.
import 'package:crimson_noir/romaji/romaji_core.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crimson_noir/romaji/reading_tables.g.dart';

void main() {
  final engine = RomajiEngine.instance;

  setUpAll(() async {
    engine.useWorker = false;
    await engine.warmUp();
  });

  Future<RomajiResult> conv(String ja) => engine.convert(ja);
  Future<RomajiToken> tok(String ja, String surface) async => (await conv(ja)).tokens.firstWhere((t) => t.surface == surface);
  List<String> roms(RomajiToken t) => t.candidates.map((c) => c.romaji).toList();

  group('morpheme boundaries (JmdictFurigana)', () {
    test('kana converter: | blocks the long vowel, keeps sokuon and n\'', () {
      expect(kanaToHepburn('こ|うり'), 'kouri');
      expect(kanaToHepburn('こうり'), 'kōri');
      expect(kanaToHepburn('かっ|こう'), 'kakkō');
      expect(kanaToHepburn('ほん|や'), "hon'ya");
      expect(kanaToHepburn('みず|うみ'), 'mizuumi');
      expect(kanaToHepburn('ほう|おう'), 'hōō');
    });
    test('小売 = kouri, not kōri', () async {
      expect((await conv('小売')).romaji, 'kouri');
      expect((await conv('小売店で買った')).romaji, 'kouriten de katta');
    });
    test('湖 = mizuumi (two morphemes inside one kanji)', () async => expect((await conv('湖')).romaji, 'mizuumi'));
    test('夕方 = yūgata (one morpheme stays long)', () async => expect((await conv('夕方')).romaji, 'yūgata'));
    test('a long vowel inside one on\'yomi stays long', () async {
      expect((await conv('学校')).romaji, 'gakkō');
      expect((await conv('空気')).romaji, 'kūki');
    });
  });

  group('何 + counter -> nan', () {
    test('何人 (JMdict) = nannin', () async {
      final t = await tok('何人いますか', '何人');
      expect(t.romaji, 'nannin');
      expect(t.ambiguous, isFalse);
      expect(t.rule, 'nan+counter');
    });
    test('何回 / 何階 from JMdict', () async {
      expect((await tok('何回', '何回')).romaji, 'nankai');
      expect((await tok('何階', '何階')).romaji, 'nangai');
    });
    test('何本 reads like 三本 (さんぼん -> なんぼん)', () async {
      final t = await tok('何本ありますか', '何本');
      expect(t.romaji, 'nanbon');
      expect(t.rule, 'nan+counter(三)');
    });
    test('何 + a counter whose sound could change, without data, is flagged, not guessed', () async {
      final r = await conv('何杯');
      expect(r.tokens.single.uncertain, isTrue);
    });
  });

  group('何 before だ/です/の/と/ど -> nan', () {
    test('です', () async {
      expect((await conv('何ですか')).romaji, 'nan desu ka');
      expect((await tok('何ですか', '何')).rule, 'nan-before-です');
    });
    test('の', () async => expect((await tok('何の本', '何')).romaji, 'nan'));
    test('と (何と言った)', () async => expect((await tok('何と言った', '何')).romaji, 'nan'));
    test('だ (lexicalized 何だ is nanda)', () async => expect((await conv('何だ')).romaji, 'nanda'));
    test('ど (synthetic morphemes)', () {
      final ts = wordsFromMorphs([
        Morph(surface: '何', pos: '名詞', pos1: '代名詞', reading: 'ナニ', basic: '何'),
        Morph(surface: 'どき', pos: '名詞', pos1: '一般', reading: 'ドキ', basic: 'どき'),
      ]);
      expect(ts.first.romaji, 'nan');
      expect(ts.first.rule, 'nan-before-ど');
    });
    test('何と何 stays nani to nani', () async {
      final r = await conv('何と何を買った');
      expect(r.romaji, startsWith('nani to nani'));
    });
    test('何 before が stays ambiguous', () async {
      final t = await tok('何がいい', '何');
      expect(t.ambiguous, isTrue);
      expect(roms(t), ['nani', 'nan']);
    });
  });

  group('〜月一日 -> tsuitachi', () {
    test('kanji month', () async {
      expect((await conv('四月一日')).romaji, 'shigatsu tsuitachi');
      expect((await tok('四月一日', '一日')).rule, 'tsuitachi');
    });
    test('digits', () async => expect((await conv('4月1日に会う')).romaji, 'shigatsu tsuitachi ni au'));
    test('十二月一日', () async => expect((await conv('十二月一日')).romaji, 'jūnigatsu tsuitachi'));
    test('without a month 一日 keeps both readings', () async {
      final t = await tok('一日休んだ', '一日');
      expect(roms(t), ['ichinichi', 'tsuitachi']);
    });
    test('先月一日 is not a dated month: stays ambiguous', () async {
      expect((await tok('先月一日', '一日')).ambiguous, isTrue);
    });
    test('一日中 has its own JMdict reading', () async => expect((await conv('一日中')).romaji, 'ichinichijū'));
  });

  test('compound particles are separate words: によっては = ni yotte wa', () async {
    expect((await conv('場合によっては無理だ')).romaji, 'baai ni yotte wa muri da');
  });

  group('何で stays ambiguous', () {
    test('nande / nani de', () async {
      final t = await tok('何で来たの', '何で');
      expect(roms(t), ['nande', 'nani de']);
      expect(t.candidates.map((c) => (c.lemma, c.dictReading)), [('何で', 'なんで'), ('何', 'なに')]);
    });
  });

  group('ambiguity table (frequency-marked JMdict readings)', () {
    test('生物: seibutsu / namamono with their own JMdict keys', () async {
      final t = await tok('生物', '生物');
      expect(roms(t), ['seibutsu', 'namamono']);
      expect(t.candidates.map((c) => c.dictReading), ['せいぶつ', 'なまもの']);
    });
    test('conjugated forms are looked up by dictionary form: 開いた', () async {
      final t = await tok('扉が開いた', '開いた');
      expect(roms(t).toSet(), {'aita', 'hiraita'});
      expect(t.candidates.every((c) => c.lemma == '開く'), isTrue);
      expect(t.candidates.map((c) => c.dictReading).toSet(), {'あく', 'ひらく'});
    });
    test('明日: all three marked readings', () async => expect(roms(await tok('明日行く', '明日')).toSet(), {'ashita', 'asu', 'myōnichi'}));
    test('人気: にんき and ひとけ both stay candidates (context decides)', () async => expect((await conv('人気がある')).romaji, 'ninki/hitoke ga aru'));
    test('readings are filtered by part of speech: 人 as a noun is hito only', () async {
      expect((await conv('あの人')).romaji, 'ano hito');
    });
    test('行った is never yutta (ゆく has no onbin of its own)', () async {
      final r = await conv('学校に行った');
      expect(r.romaji, 'gakkō ni itta');
    });
    test('romajiWith applies a choice', () async {
      final r = await conv('生物');
      expect(r.romajiWith({0: 'ナマモノ'}), 'namamono');
      expect(r.romaji, 'seibutsu/namamono');
    });
  });

  group('idiom-only readings: standalone 入る is hairu (いる only in fixed expressions)', () {
    test('the table holds exactly 入る いる, with JMdict expression starts', () {
      expect(idiomOnlyReadings.keys.toList(), ['入る']);
      expect(idiomOnlyReadings['入る']!.keys.toList(), ['いる']);
      expect(idiomOnlyReadings['入る']!['いる'], containsAll(['堂に', '悦に', '念の', '聞き', '恐れ']));
      expect(idiomOnlyReadings['入る']!['いる'], isNot(contains('手に'))); // 手に入る = てにはいる
    });
    test('入る / 入って / 入った / 入ります standalone are certain', () async {
      for (final (ja, surface, rom) in [
        ('部屋に入る', '入る', 'hairu'),
        ('冷蔵庫に入っていた生物を食べた', '入って', 'haitte'),
        ('入った', '入った', 'haitta'),
        ('手に入った', '入った', 'haitta'),
        ('歩いて入った', '入った', 'haitta'),
        ('風呂に入ります', '入ります', 'hairimasu'),
      ]) {
        final t = await tok(ja, surface);
        expect(t.romaji, rom, reason: ja);
        expect(t.ambiguous, isFalse, reason: ja);
        expect(t.rule, 'idiom-only:入る', reason: ja);
      }
      expect((await conv('冷蔵庫に入っていた生物を食べた')).romaji, 'reizōko ni haitte ita seibutsu/namamono o tabeta');
    });
    test('after a JMdict expression start いる stays a candidate', () async {
      expect(roms(await tok('堂に入っている', '入って')), ['haitte', 'itte']);
      expect(roms(await tok('念の入った仕事', '入った')), ['haitta', 'itta']);
      expect(roms(await tok('話が佳境に入った', '入った')), ['haitta', 'itta']);
    });
    test('idioms IPADIC keeps as one word keep their own いる reading', () async {
      expect((await conv('気に入った')).romaji, 'kiniitta');
      expect((await conv('恐れ入ります')).romaji, 'osoreirimasu');
      expect((await conv('聞き入る')).romaji, 'kikiiru');
    });
    test('入れる is a different verb and stays ireru', () async => expect((await conv('箱に入れる')).romaji, 'hako ni ireru'));
  });

  group('candidate order (everyday reading first)', () {
    test('金 at the start of a sentence is the noun: kane/kin first, the surname Kimu last', () async {
      final t = await tok('金がない。', '金');
      expect(roms(t), ['kane', 'kin', 'Kimu']);
      expect((await conv('金がない。')).romaji, startsWith('kane/kin/Kimu ga nai'));
      expect(roms(await tok('金はどこ？', '金')), ['kane', 'kin']);
    });
    test('金さん: with a name suffix the surname comes first', () async {
      final r = await conv('金さんが来た。');
      expect(r.tokens.first.candidates.first.romaji, 'Kimu-san');
    });
    test('本日本人 = hon nihonjin first; the other parse 本日 本人 honjitsu honnin is a candidate', () async {
      expect((await conv('本日本人が来た。')).romaji, 'hon nihonjin/hon nipponjin/honjitsu honnin ga kita.');
      expect(roms(await tok('本日本人が来た。', '本日本人')), ['hon nihonjin', 'hon nipponjin', 'honjitsu honnin']);
      expect((await conv('本研究')).romaji, 'hon kenkyū');
    });
    test("金正恩 is a Korean name: Kimu Jon'un first, the on'yomi Kin Shōon as a candidate", () async {
      expect(roms(await tok('金正恩が来た。', '金正恩')), ["Kimu Jon'un", 'Kin Shōon']);
      expect((await conv('北朝鮮の金正恩')).romaji, "Kitachōsen no Kimu Jon'un/Kin Shōon");
      expect((await conv('金正恩氏')).romaji, "Kimu Jon'un-shi/Kin Shōon-shi");
      expect(roms(await tok('金正日', '金正日')), ["Kimu Jon'iru", 'Kin Shōnichi']);
      // 金 alone keeps its noun readings
      expect(roms(await tok('金がない。', '金')), ['kane', 'kin', 'Kimu']);
    });
    test('字 = ji first, the rare aza after it', () async {
      expect(roms(await tok('この字は読めない。', '字')), ['ji', 'aza']);
      expect(roms(await tok('字を書く。', '字')), ['ji', 'aza']);
    });
  });
}
