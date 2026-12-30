// Cooking section logic (no widgets): entries with the «جدید / 新» flag, search keys, filters, the servings scaler,
// quantity formatting and favourites. Packs: assets/content/cooking_fa.json (Japanese sweets and dishes explained in
// Persian) and cooking_ja.json (Iranian sweets and dishes explained in Japanese with furigana), built by
// tools/cooking/build_cooking.py from data/cooking. Filtering runs off the UI thread (OffMain.run).
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/mode/app_side.dart';
import '../learn/learn_widgets.dart' show maps;

/// How long a recipe added (or changed) on a date keeps its «جدید / 新» badge.
const kCookingNewDays = 60;

List<Map<String, dynamic>> cookingEntries(Map<String, dynamic> pack, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return [
    for (final e in maps(pack['entries']))
      () {
        final d = DateTime.tryParse(e['updated'] as String? ?? e['added'] as String? ?? '');
        final recent = d != null && today.difference(d).inDays <= kCookingNewDays;
        return (recent && e['_new'] != true) ? {...e, '_new': true, 'updated': e['updated'] ?? e['added']} : e;
      }(),
  ];
}

/// The Japanese dish name (fa side) or the Japanese name (ja side) as plain text without readings.
String cookingTitle(Map<String, dynamic> e, bool ja) => ja ? rubyBase(e['name_ja'] as String? ?? '') : (e['name_fa'] as String? ?? '');

/// Persian / Arabic letter variants folded, ZWNJ and harakat dropped, lower case — so «کیک» finds «كيك» and «ته‌چین»
/// finds «ته چین».
String foldSearch(String s) => s
    .toLowerCase()
    .replaceAll('ي', 'ی')
    .replaceAll('ى', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp('[\u064B-\u0652\u0670\u0640]'), '')
    .replaceAll(RegExp('[\u200c\u200d ]+'), '');

/// Everything a reader may type: names in both languages, reading, romaji / Finglish, background, ingredients.
String cookingSearchKey(Map<String, dynamic> e) {
  final ja = e['name_ja'] as String? ?? '';
  final parts = <String>[
    e['name_fa'] as String? ?? '',
    rubyBase(ja),
    kanaOnly(ja),
    e['reading'] as String? ?? '',
    e['romaji'] as String? ?? '',
    e['finglish'] as String? ?? '',
    rubyBase(e['about'] as String? ?? ''),
    for (final i in maps(e['ingredients'])) rubyBase(i['n'] as String? ?? ''),
  ];
  return foldSearch(parts.join(' '));
}

@immutable
class CookingFilter {
  const CookingFilter({this.query = '', this.cat, this.veg = false, this.noPork = false, this.noAlcohol = false, this.difficulty, this.maxMinutes, this.favOnly = false, this.favs = const {}});
  final String query;
  final String? cat; // sweet | dish | null = all
  final bool veg, noPork, noAlcohol, favOnly;
  final int? difficulty; // 1..3
  final int? maxMinutes; // 30, 60, 120
  final Set<String> favs;

  CookingFilter copyWith({String? query, Object? cat = _keep, bool? veg, bool? noPork, bool? noAlcohol, Object? difficulty = _keep, Object? maxMinutes = _keep, bool? favOnly, Set<String>? favs}) => CookingFilter(
        query: query ?? this.query,
        cat: identical(cat, _keep) ? this.cat : cat as String?,
        veg: veg ?? this.veg,
        noPork: noPork ?? this.noPork,
        noAlcohol: noAlcohol ?? this.noAlcohol,
        difficulty: identical(difficulty, _keep) ? this.difficulty : difficulty as int?,
        maxMinutes: identical(maxMinutes, _keep) ? this.maxMinutes : maxMinutes as int?,
        favOnly: favOnly ?? this.favOnly,
        favs: favs ?? this.favs,
      );

  bool get any => query.trim().isNotEmpty || cat != null || veg || noPork || noAlcohol || difficulty != null || maxMinutes != null || favOnly;
}

const Object _keep = Object();

/// Pure filter (sendable data only), run with OffMain.run so typing never waits on the UI thread.
List<Map<String, dynamic>> filterCooking(List<Map<String, dynamic>> all, CookingFilter f) {
  final q = foldSearch(f.query.trim());
  return [
    for (final e in all)
      if ((f.cat == null || e['cat'] == f.cat) &&
          (!f.veg || e['veg'] == true) &&
          (!f.noPork || e['pork'] != true) &&
          (!f.noAlcohol || e['alcohol'] != true) &&
          (f.difficulty == null || e['difficulty'] == f.difficulty) &&
          (f.maxMinutes == null || ((e['minutes'] as num?) ?? 9999) <= f.maxMinutes!) &&
          (!f.favOnly || f.favs.contains(e['id'])) &&
          (q.isEmpty || cookingSearchKey(e).contains(q)))
        e,
  ];
}

// ───────────────────────────── servings scaler ─────────────────────────────

/// Quantity for [servings] when the recipe is written for [base]. null stays null ("to taste").
double? scaleQty(num? q, int base, int servings) => q == null ? null : q * servings / (base <= 0 ? 1 : base);

// ¼ ½ ¾ are in every font the app ships; ⅓ ⅔ are not in the Japanese font (they drew as a box), so thirds are written 1/3.
const _fractions = <(double, String)>[(0.25, '¼'), (0.33, '1/3'), (0.5, '½'), (0.66, '2/3'), (0.75, '¾')];

/// 1.5 → "1½" for spoons and pieces, grams and millilitres rounded sensibly (≥100 → step 5, ≥10 → whole, else 1 decimal).
String formatQty(double q, String? unit, {bool faNum = false}) {
  String out;
  if (unit == 'g' || unit == 'ml') {
    final r = q >= 100 ? (q / 5).round() * 5.0 : (q >= 10 ? q.roundToDouble() : (q * 10).round() / 10);
    out = r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(1);
  } else {
    final whole = q.floor();
    final frac = q - whole;
    String? f;
    for (final (k, glyph) in _fractions) {
      if ((frac - k).abs() < 0.06) f = glyph;
    }
    if (frac < 0.06) {
      out = '$whole';
    } else if (frac > 0.94) {
      out = '${whole + 1}';
    } else if (f != null) {
      out = whole == 0 ? f : (f.contains('/') ? '$whole $f' : '$whole$f');
    } else {
      out = q.toStringAsFixed(1);
    }
  }
  if (!faNum) return out;
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return out.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]).replaceAll('.', '٫');
}

String unitLabel(String? u, bool ja) => switch (u) {
      'g' => ja ? 'g' : 'گرم',
      'ml' => ja ? 'ml' : 'میلی‌لیتر',
      'pc' => ja ? '' : 'عدد',
      'tbsp' => ja ? '大さじ' : 'قاشق غذاخوری',
      'tsp' => ja ? '小さじ' : 'قاشق چای‌خوری',
      'pinch' => ja ? 'ひとつまみ' : 'یک پر',
      'bunch' => ja ? '束' : 'دسته',
      _ => '',
    };

/// The amount as a reader writes it: «۲۰۰ گرم», «۱½ قاشق غذاخوری», «به اندازه‌ی لازم»; 「200g」「大さじ1½」「適量」.
String amountText(Map<String, dynamic> ing, int base, int servings, bool ja) {
  final q = scaleQty(ing['q'] as num?, base, servings);
  final u = ing['u'] as String?;
  if (q == null) return ja ? '適量' : 'به اندازه‌ی لازم';
  if (u == 'pinch' && q <= 1.06) return unitLabel(u, ja);
  final n = formatQty(q, u, faNum: !ja);
  if (ja) {
    return switch (u) {
      'tbsp' || 'tsp' => '${unitLabel(u, true)}$n',
      'g' || 'ml' => '$n${unitLabel(u, true)}',
      'pc' => n,
      _ => '$n${unitLabel(u, true)}',
    };
  }
  final l = unitLabel(u, false);
  return l.isEmpty ? n : '$n $l';
}

String minutesText(int m, bool ja) {
  if (m >= 1440) {
    final d = (m / 1440).round();
    return ja ? '約$d日' : 'حدود ${_fa(d)} روز';
  }
  if (m >= 60) {
    final h = m ~/ 60, r = m % 60;
    if (ja) return r == 0 ? '$h時間' : '$h時間$r分';
    return r == 0 ? '${_fa(h)} ساعت' : '${_fa(h)} ساعت و ${_fa(r)} دقیقه';
  }
  return ja ? '$m分' : '${_fa(m)} دقیقه';
}

String _fa(int n) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return n.toString().replaceAllMapped(RegExp(r'\d'), (x) => fa[int.parse(x[0]!)]);
}

// ───────────────────────────── favourites ─────────────────────────────

class CookingFavs {
  CookingFavs._();
  static final Map<bool, ValueNotifier<Set<String>>> _n = {};

  static ValueNotifier<Set<String>> of(bool ja) => _n.putIfAbsent(ja, () {
        final v = ValueNotifier<Set<String>>(<String>{});
        SharedPreferences.getInstance().then((p) => v.value = (p.getStringList(_key(ja)) ?? const []).toSet()).catchError((_) => v.value);
        return v;
      });

  static String _key(bool ja) => 'cooking_favs_${ja ? 'ja' : 'fa'}';

  static Future<void> toggle(bool ja, String id) async {
    final v = of(ja);
    final s = {...v.value};
    s.contains(id) ? s.remove(id) : s.add(id);
    v.value = s;
    try {
      await (await SharedPreferences.getInstance()).setStringList(_key(ja), s.toList()..sort());
    } catch (_) {}
  }

  @visibleForTesting
  static void resetForTests() => _n.clear();
}

/// Allergen labels in the reader's language.
String allergenLabel(String a, bool ja) => ja
    ? switch (a) {
        'wheat' => '小麦',
        'egg' => '卵',
        'soy' => '大豆',
        'sesame' => 'ごま',
        'nuts' => 'ナッツ',
        'peanut' => '落花生',
        'dairy' => '乳',
        'fish' => '魚',
        'shellfish' => 'えび・かに・貝',
        _ => a,
      }
    : switch (a) {
        'wheat' => 'گندم/گلوتن',
        'egg' => 'تخم‌مرغ',
        'soy' => 'سویا',
        'sesame' => 'کنجد',
        'nuts' => 'مغزها',
        'peanut' => 'بادام‌زمینی',
        'dairy' => 'لبنیات',
        'fish' => 'ماهی',
        'shellfish' => 'صدف و میگو',
        _ => a,
      };

final _rubyRun = RegExp(r'(?:[\u3400-\u9fff\uf900-\ufaff々]+《[^》]+》){2,}');
final _rubyOne = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');

/// Kanji written one by one with their readings and nothing between them (長《ちょう》粒《りゅう》米《まい》,
/// 少《しょう》々《しょう》) become one ruby group (長粒米《ちょうりゅうまい》) for drawing: a reading wider than its single
/// kanji then sits over the whole word instead of running into the next kanji's reading. The text is unchanged.
String rubyJoin(String s) => s.replaceAllMapped(_rubyRun, (m) {
      final parts = _rubyOne.allMatches(m[0]!).toList();
      return '${parts.map((p) => p[1]).join()}《${parts.map((p) => p[2]).join()}》';
    });
