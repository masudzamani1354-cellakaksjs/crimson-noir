import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  final engine = RomajiEngine.instance;
  setUpAll(() async { engine.useWorker = false; await engine.warmUp(); });
  test('probe', () async {
    for (final s in ['二十匹', '三十杯', '八本', '六冊', '三階', '一ヶ月', '十八歳', '四時間', '四分間', '二十分間', '十日間', '一日間', '三日間かかった。', '一日に三回薬を飲む。', '人気のない道。', '人気のある歌手', '三百人', '二千円', '十四日', '二十日', '三個', '十回', '八匹', '一日中', '十五夜']) {
      final r = await engine.convert(s);
      print('$s → ${r.romaji}   | ${r.tokens.map((t) => "${t.surface}:${t.romaji}${t.ambiguous ? "?" : ""}/${t.rule}").join(" ")}');
    }
  });
}
