import 'package:crimson_noir/romaji/kana_hepburn.dart';
import 'package:flutter_test/flutter_test.dart';
void main(){ test('p',(){ for(final k in ['っ','ッ','ー','か','きゃ','ファ','ヴ','トゥ','ウォ','を','ん','ぢ','コーヒー','きって','ニチ','たべる','こう','ジャ']) {
  print('$k -> ${kanaToHepburn(k)} / ${readingToHepburn(k)}');
}});}
