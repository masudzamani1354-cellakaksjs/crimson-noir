// Every VOICEVOX speaker/style inside the voice models (.vvm) the user downloaded, for the app-wide voice picker.
// A .vvm is a zip archive with a metas.json (speakers → styles → style ids); the app reads it from each downloaded
// file, with assets/voice/vvm_metas.json (the same data for every model of release 0.17.1) as the fallback.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';

import 'voice_policy.dart';
import '../core/mode/app_side.dart';

/// One on-device voice: a style of a speaker inside a downloaded model.
class PackVoice {
  const PackVoice({required this.vvm, required this.style, required this.speaker, required this.styleName});
  final String vvm;
  final int style;
  final String speaker;
  final String styleName;

  String get id => '$vvm#$style';
  String get styleFa => styleNameFa(styleName);
  String get labelFa => '$speaker · $styleFa';

  Map<String, Object> toJson() => {'vvm': vvm, 'style': style, 'speaker': speaker, 'style_name': styleName};
  static PackVoice? fromJson(Object? j) {
    if (j is! Map) return null;
    final vvm = j['vvm'], style = j['style'];
    if (vvm is! String || style is! num) return null;
    return PackVoice(vvm: vvm, style: style.toInt(), speaker: j['speaker'] as String? ?? '', styleName: j['style_name'] as String? ?? '');
  }

  @override
  bool operator ==(Object o) => o is PackVoice && o.vvm == vvm && o.style == style;
  @override
  int get hashCode => Object.hash(vvm, style);
}

/// A second style blended into the app-wide voice: [rate] of [voice] (0..1, e.g. 0.3 = 70% base + 30% this).
class PackMix {
  const PackMix(this.voice, this.rate);
  final PackVoice voice;
  final double rate;

  Map<String, Object> toJson() => {...voice.toJson(), 'rate': rate};
  static PackMix? fromJson(Object? j) {
    final v = PackVoice.fromJson(j);
    final r = j is Map ? j['rate'] : null;
    if (v == null || r is! num) return null;
    return PackMix(v, r.toDouble().clamp(0.0, 1.0));
  }
}

class VvmSpeaker {
  const VvmSpeaker(this.name, this.styles);
  final String name;
  final List<(String, int)> styles;
}

/// Japanese style names → Persian.
const Map<String, String> kStyleFa = {
  'ノーマル': 'معمولی', 'ふつう': 'معمولی', 'あまあま': 'شیرین/لوس', '甘々': 'شیرین/لوس', 'ツンツン': 'تند/بداخلاق', 'セクシー': 'اغواگر',
  'ささやき': 'نجوا', '囁き': 'نجوا', 'ヒソヒソ': 'پچ‌پچ', '内緒話': 'پچ‌پچ (حرف درگوشی)',
  'ぬいぐるみver.': 'نسخه‌ی عروسکی', '人間ver.': 'نسخه‌ی انسانی', '人間（怒り）ver.': 'نسخه‌ی انسانی (عصبانی)', '鬼ver.': 'نسخه‌ی دیو',
  'ツクモちゃん': 'تسوکوموچان (شخصیت دوم)', '喜び': 'شاد', 'わーい': 'شاد', '楽々': 'سرحال',
  'たのしい': 'شاد', '明るい': 'روشن و شاد', 'うきうき': 'سرخوش', '元気': 'پرانرژی', '熱血': 'پرشور', '覚醒': 'بیدار و پرانرژی',
  '悲しみ': 'غمگین', 'かなしみ': 'غمگین', '哀しみ': 'غمگین', 'かなしい': 'غمگین', 'なみだめ': 'بغض‌کرده', 'びえーん': 'گریان',
  '泣き': 'گریان', '絶望と敗北': 'ناامید', 'ツンギレ': 'عصبانی', '怒り': 'عصبانی', 'おこ': 'عصبانی', '不機嫌': 'بداخلاق',
  'しっとり': 'آرام و لطیف', 'おちつき': 'آرام', 'のんびり': 'آسوده', 'けだるげ': 'بی‌حال', '低血圧': 'خواب‌آلود',
  'ヘロヘロ': 'خسته', 'へろへろ': 'خسته', 'よわよわ': 'ضعیف', 'つよつよ': 'قوی', 'びくびく': 'ترسیده', 'こわがり': 'ترسو',
  '恐怖': 'وحشت‌زده', 'おどおど': 'دستپاچه', '人見知り': 'خجالتی', 'おどろき': 'شگفت‌زده', 'ぶりっ子': 'لوس', 'ボーイ': 'پسرانه',
  'クイーン': 'ملکه‌وار', 'シリアス': 'جدی', '呆れ': 'کلافه', '実況風': 'گزارشگر', 'アナウンス': 'گوینده', '読み聞かせ': 'قصه‌گو',
  'ロリ': 'بچگانه', '第二形態': 'فرم دوم', 'つぼみ': 'غنچه',
};

/// The Japanese-speaker side shows VOICEVOX's own style name.
String styleNameFa(String ja) => isJaSide ? ja : (kStyleFa[ja] ?? ja);

/// Natural, clean, adult voices offered first (and marked «پیشنهادی»): calm 冥鳴ひまり, clear 九州そら, neutral
/// 四国めたん, warm 青山龍星, light 剣崎雌雄, the narrator 雀松朱司. Ids as `vvm#style`.
const List<String> kRecommendedVoices = ['1.vvm#14', '2.vvm#16', '0.vvm#2', '15.vvm#13', '4.vvm#21', '12.vvm#52', '21.vvm#107', '24.vvm#118'];

/// Speakers never offered (user rule / licence).
const Set<String> kExcludedSpeakers = {'もち子さん', 'No.7'};

class VoiceModels {
  static Map<String, List<VvmSpeaker>>? _table;

  /// Parses vvm_metas.json (or a .vvm's metas.json list) into speakers.
  static List<VvmSpeaker> parseSpeakers(Object? list) => [
    for (final s in (list as List? ?? const []))
      if (s is Map && !kExcludedSpeakers.contains(s['name']))
        VvmSpeaker(s['name'] as String, [
          for (final st in (s['styles'] as List? ?? const []))
            if (st is List && st.length >= 2)
              (st[0] as String, (st[1] as num).toInt())
            else if (st is Map && (st['type'] == null || st['type'] == 'talk' || st['type'] == 'streaming_talk'))
              (st['name'] as String, (st['id'] as num).toInt()),
        ].where((st) => styleAllowed(s['name'] as String, st.$1)).toList()), // product rule: voice_policy.dart
  ];

  static Future<Map<String, List<VvmSpeaker>>> table([AssetBundle? bundle]) async {
    if (_table != null) return _table!;
    try {
      final j = jsonDecode(await (bundle ?? rootBundle).loadString('assets/voice/vvm_metas.json')) as Map<String, dynamic>;
      return _table = {for (final e in (j['models'] as Map).entries) e.key as String: parseSpeakers((e.value as Map)['speakers'])};
    } catch (_) {
      return _table = {};
    }
  }

  /// Size (MB) of each model in the table, for download buttons.
  static Future<Map<String, int>> sizesMb([AssetBundle? bundle]) async {
    try {
      final j = jsonDecode(await (bundle ?? rootBundle).loadString('assets/voice/vvm_metas.json')) as Map<String, dynamic>;
      return {for (final e in (j['models'] as Map).entries) e.key as String: ((e.value as Map)['mb'] as num).toInt()};
    } catch (_) {
      return {};
    }
  }

  /// Speakers inside a downloaded .vvm, read from its own metas.json (null when it cannot be read).
  static List<VvmSpeaker>? readVvm(String path) {
    InputFileStream? input;
    try {
      input = InputFileStream(path);
      final z = ZipDecoder().decodeStream(input);
      final f = z.findFile('metas.json');
      final bytes = f?.readBytes();
      if (bytes == null) return null;
      return parseSpeakers(jsonDecode(utf8.decode(bytes)));
    } catch (_) {
      return null;
    } finally {
      try {
        input?.closeSync();
      } catch (_) {}
    }
  }

  /// Every voice (speaker × style) in [installed] (.vvm file names in [modelsDir]); a style id that appears in two
  /// models is listed once. Recommended voices first, then model order.
  static Future<List<PackVoice>> voices(Set<String> installed, {String? modelsDir, AssetBundle? bundle}) async {
    final t = await table(bundle);
    final out = <PackVoice>[];
    final seen = <int>{};
    final names = installed.toList()..sort(_vvmOrder);
    for (final vvm in names) {
      List<VvmSpeaker>? sp;
      if (modelsDir != null) sp = readVvm('$modelsDir${Platform.pathSeparator}$vvm');
      sp ??= t[vvm] ?? const [];
      for (final s in sp) {
        for (final (name, id) in s.styles) {
          if (seen.add(id)) out.add(PackVoice(vvm: vvm, style: id, speaker: s.name, styleName: name));
        }
      }
    }
    int rank(PackVoice v) {
      final i = kRecommendedVoices.indexOf(v.id);
      return i < 0 ? 1000 : i;
    }

    final rec = out.where((v) => rank(v) < 1000).toList()..sort((a, b) => rank(a).compareTo(rank(b)));
    return [...rec, ...out.where((v) => rank(v) >= 1000)];
  }

  static int _vvmOrder(String a, String b) {
    int n(String v) => v.startsWith('n') ? 1000 + (int.tryParse(v.substring(1).split('.').first) ?? 0) : int.tryParse(v.split('.').first) ?? 999;
    return n(a).compareTo(n(b));
  }
}
