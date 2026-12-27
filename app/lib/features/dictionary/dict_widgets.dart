import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'dict_db.dart';
import 'user_store.dart';
import '../../core/mode/app_side.dart';

/// Persian labels for the JMdict codes users see most. Unknown codes fall back to JMdict's English.
const Map<String, String> posFa = {
  'n': 'اسم',
  'n-pr': 'اسم خاص',
  'n-adv': 'اسمِ قیدی',
  'n-t': 'اسم زمان',
  'n-suf': 'اسم پسوندی',
  'n-pref': 'اسم پیشوندی',
  'pn': 'ضمیر',
  'num': 'عدد',
  'ctr': 'شمارنده',
  'adv': 'قید',
  'adv-to': 'قید (با と)',
  'conj': 'حرف ربط',
  'int': 'حرف ندا',
  'prt': 'ادات (حرف اضافه)',
  'exp': 'عبارت',
  'pref': 'پیشوند',
  'suf': 'پسوند',
  'cop': 'فعل ربطی',
  'aux': 'کمکی',
  'aux-v': 'فعل کمکی',
  'aux-adj': 'صفت کمکی',
  'adj-i': 'صفتِ ـい',
  'adj-ix': 'صفتِ ـい (よい/いい)',
  'adj-na': 'صفتِ ـな',
  'adj-no': 'اسمِ صفت‌ساز (با の)',
  'adj-pn': 'صفت پیش‌اسمی',
  'adj-t': 'صفتِ ـたる',
  'adj-f': 'پیش‌اسمی',
  'adj-shiku': 'صفت کهن (شیکو)',
  'adj-ku': 'صفت کهن (کو)',
  'adj-nari': 'صفت کهن (ناری)',
  'v1': 'فعل گروه ۲ (ichidan)',
  'v1-s': 'فعل گروه ۲ (ویژه)',
  'vk': 'فعل بی‌قاعدهٔ 来る',
  'vs': 'اسم + する',
  'vs-i': 'فعل بی‌قاعدهٔ する',
  'vs-s': 'فعل ـする (ویژه)',
  'vs-c': 'فعل ـす (کهن)',
  'vz': 'فعل ـずる',
  'vi': 'لازم',
  'vt': 'متعدی',
  'v5aru': 'فعل گروه ۱ (ـある)',
  'v5u-s': 'فعل گروه ۱ (ویژه)',
  'v5k-s': 'فعل گروه ۱ (行く)',
  'vr': 'فعل بی‌قاعدهٔ ـり',
  'vn': 'فعل بی‌قاعدهٔ ـぬ',
  'unc': 'نامشخص',
};

String posLabel(String code, Map<String, String> en) {
  if (posFa.containsKey(code)) return loc(posFa[code]!);
  if (code.startsWith('v5')) return tr('فعل گروه ۱ (godan)', '五段動詞');
  if (code.startsWith('v2') || code.startsWith('v4')) return tr('فعل کهن', '古い動詞');
  return en[code] ?? code;
}

/// Usage / register tags: label + tone (0 neutral, 1 polite/honorific, 2 casual, 3 offensive).
const Map<String, (String, int)> miscFa = {
  'hon': ('محترمانه (سون‌کیگو)', 1),
  'hum': ('فروتنانه (کنجوگو)', 1),
  'pol': ('مؤدبانه (تِیْنه‌گو)', 1),
  'form': ('رسمی', 1),
  'col': ('محاوره‌ای', 2),
  'fam': ('خودمانی', 2),
  'sl': ('عامیانه', 2),
  'm-sl': ('عامیانهٔ مانگا', 2),
  'net-sl': ('عامیانهٔ اینترنتی', 2),
  'male': ('گفتار مردانه', 2),
  'fem': ('گفتار زنانه', 2),
  'chn': ('زبان کودکانه', 2),
  'joc': ('شوخی', 2),
  'vulg': ('رکیک', 3),
  'X': ('بسیار رکیک', 3),
  'derog': ('تحقیرآمیز', 3),
  'sens': ('حساس', 3),
  'euph': ('به‌گویی (حسن تعبیر)', 0),
  'arch': ('کهن', 0),
  'obs': ('منسوخ', 0),
  'dated': ('قدیمی', 0),
  'hist': ('تاریخی', 0),
  'rare': ('نادر', 0),
  'poet': ('شاعرانه', 0),
  'uk': ('معمولاً با کانا', 0),
  'id': ('اصطلاح', 0),
  'proverb': ('ضرب‌المثل', 0),
  'yoji': ('چهارکانجی (یوجی‌جوکوگو)', 0),
  'on-mim': ('نام‌آوا / حالت‌نما', 0),
  'abbr': ('مخفف', 0),
  'char': ('نام شخصیت', 0),
  'work': ('نام اثر', 0),
  'litf': ('ادبی', 0),
  'aphorism': ('کلمات قصار', 0),
  'quote': ('نقل‌قول', 0),
  'rkb': ('قدیمی/نادر', 0),
};

const Map<String, String> formInfoFa = {
  'ateji': 'آتجی (کانجی آوایی)',
  'iK': 'کانجی نامعمول',
  'ik': 'کانای نامعمول',
  'io': 'اوکوریگانای نامعمول',
  'oK': 'کانجی منسوخ',
  'ok': 'کانای منسوخ',
  'rK': 'شکل کانجی نادر',
  'rk': 'شکل کانای نادر',
  'sK': 'شکل جست‌وجو',
  'sk': 'شکل جست‌وجو',
  'gikun': 'گیکون (خوانش معنایی)',
};

Color toneColor(int tone) => switch (tone) {
  1 => CN.accent,
  3 => CN.primary,
  2 => CN.text,
  _ => CN.textDim,
};

class MiscChip extends StatelessWidget {
  const MiscChip(this.code, {super.key, this.en});
  final String code;
  final String? en;
  @override
  Widget build(BuildContext context) {
    final m = miscFa[code];
    return TagChip(m != null ? loc(m.$1) : (en ?? code), color: toneColor(m?.$2 ?? 0));
  }
}

String jlptLabel(int level) => tr('سطح \u2066JLPT N$level\u2069', 'JLPT N$level');

/// Label for the kanji Persian meanings (AI translation of KANJIDIC2's English).
const kanjiFaSourceLabel = 'ترجمه هوش مصنوعی از KANJIDIC2';

/// Kanji meanings: Persian first (RTL, main), English from KANJIDIC2 below in smaller text, plus the
/// source label. Falls back to English only when there is no Persian.
///
/// The full (non-compact) form is the kanji's detail view: it shows EVERY Persian meaning as a numbered
/// list (KANJIDIC order, most common first) and every English meaning below, never truncated.
/// The compact form (headers, cards) shows the first [maxFa] Persian / 3 English meanings with "…".
class KanjiMeanings extends StatelessWidget {
  const KanjiMeanings(this.kanji, {super.key, this.compact = false, this.maxFa});
  final KanjiInfo kanji;

  /// Compact: header use (bigger Persian, short English line, no label).
  final bool compact;

  /// Compact only: how many Persian meanings to show before "…".
  final int? maxFa;

  @override
  Widget build(BuildContext context) {
    if (kanji.meaningsFa.isEmpty && kanji.meanings.isEmpty) return const SizedBox.shrink();
    return compact ? _compact() : _full();
  }

  Widget _compact() {
    final fa = kanjiMeaningsPreview(kanji.meaningsFa, maxFa ?? 3, tr('، ', '、'));
    final en = kanjiMeaningsPreview(kanji.meanings, 3, kanji.meaningsFa.isEmpty ? ', ' : ' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (fa.isNotEmpty)
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              fa,
              textAlign: TextAlign.start,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: CN.text, height: 1.5),
            ),
          ),
        if (en.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: fa.isEmpty ? 0 : 3),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                en,
                textAlign: TextAlign.start,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: fa.isEmpty
                    ? TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: CN.text)
                    : TextStyle(fontSize: 12.5, color: CN.textDim),
              ),
            ),
          ),
      ],
    );
  }

  Widget _full() {
    final fa = kanji.meaningsFa;
    final en = kanji.meanings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (fa.isNotEmpty)
          Directionality(
            textDirection: TextDirection.rtl,
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                for (var i = 0; i < fa.length; i++)
                  Text.rich(
                    key: ValueKey('kanji-fa-$i'),
                    TextSpan(children: [
                      TextSpan(
                        text: '${faDigits(i + 1)}. ',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: CN.accent.withValues(alpha: 0.85)),
                      ),
                      TextSpan(
                        text: fa[i],
                        style: TextStyle(
                          fontSize: i == 0 ? 18 : 16,
                          fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                          color: CN.text,
                          height: 1.5,
                        ),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        if (en.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: fa.isEmpty ? 0 : 8),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                en.join(fa.isEmpty ? ', ' : ' · '),
                textAlign: TextAlign.start,
                style: fa.isEmpty
                    ? TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: CN.text)
                    : TextStyle(fontSize: 13, color: CN.textDim, height: 1.4),
              ),
            ),
          ),
        if (fa.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 12, color: CN.accent.withValues(alpha: 0.8)),
                const SizedBox(width: 4),
                Text(loc(kanjiFaSourceLabel), style: TextStyle(fontSize: 10.5, color: CN.accent.withValues(alpha: 0.8))),
              ],
            ),
          ),
      ],
    );
  }
}

/// The first [n] meanings joined by [sep], with "…" when more follow (cards, grids, headers).
String kanjiMeaningsPreview(List<String> meanings, int n, String sep) =>
    meanings.length <= n ? meanings.join(sep) : '${meanings.take(n).join(sep)}${sep.trim()}…';

/// Shows the dictionary once its database is ready (extracting it on first launch).
class DictGate extends StatefulWidget {
  const DictGate({super.key, required this.builder});
  final Widget Function(BuildContext context, DictDb db, UserStore user) builder;

  @override
  State<DictGate> createState() => _DictGateState();
}

class _DictGateState extends State<DictGate> {
  UserStore? _user;
  late Future<bool> _f;

  @override
  void initState() {
    super.initState();
    _f = _load();
  }

  Future<bool> _load() async {
    final ok = await DictDb.instance.open();
    if (!ok) return false;
    try {
      _user = await UserStore.open();
    } catch (e) {
      DictDb.instance.error = tr('پایگاه دادهٔ واژه‌های من باز نشد: $e', 'わたしの単語のデータが開けませんでした：$e');
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final db = DictDb.instance;
    return FutureBuilder<bool>(
      future: _f,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const _Preparing();
        if (snap.data == true && _user != null) return widget.builder(context, db, _user!);
        if (db.status.value == DictStatus.missing) {
          return EmptyState(
            icon: Icons.inventory_2_outlined,
            title: tr('دادهٔ واژه‌نامهٔ آفلاین در این نسخه نیست', 'このアプリにはオフライン辞書のデータが入っていません'),
            subtitle: tr('این نسخه بدون فایل dict.sqlite ساخته شده است. نسخهٔ ساخته‌شده در GitHub Actions (build-apk) آن را دارد.', 'このアプリは dict.sqlite なしで作られました。GitHub Actions（build-apk）で作ったものには入っています。'),
          );
        }
        return EmptyState(
          icon: Icons.error_outline_rounded,
          title: tr('باز کردن واژه‌نامه ناموفق بود', '辞書を開けませんでした'),
          subtitle: db.error ?? tr('خطای ناشناخته', '原因不明のエラー'),
          action: FilledButton(onPressed: () => setState(() => _f = _load()), child: Text(tr('تلاش دوباره', 'もう一度'))),
        );
      },
    );
  }
}

class _Preparing extends StatelessWidget {
  const _Preparing();
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
                '辞',
                style: JaText.style(size: 72, weight: FontWeight.w700, color: CN.primary),
              )
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scaleXY(begin: 0.92, end: 1.06, duration: 900.ms, curve: Curves.easeInOut)
              .fade(begin: 0.6, end: 1),
          const SizedBox(height: 16),
          Text(tr('در حال آماده‌سازی واژه‌نامهٔ آفلاین…', 'オフライン辞書を準備しています…'), style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(tr('فقط بار اول چند ثانیه طول می‌کشد.', '時間がかかるのは最初だけです。'), style: TextStyle(fontSize: 12, color: CN.textDim)),
          const SizedBox(height: 18),
          SizedBox(
            width: 160,
            child: LinearProgressIndicator(minHeight: 3, color: CN.primary, backgroundColor: CN.surface),
          ),
        ],
      ),
    );
  }
}

/// Whether the dictionary shows the English JMdict glosses next to the Persian ones (Settings → واژه‌نامه).
/// English is always shown when a word or sense has no Persian.
bool dictShowEnglish() => !AppServices.isReady || AppServices.I.settings.dictShowEnglish;

/// Small, honest label for machine-translated Persian (offline glosses and the AI meaning alike).
class MachineTranslationBadge extends StatelessWidget {
  const MachineTranslationBadge({super.key});
  @override
  Widget build(BuildContext context) {
    // No fill: the text tier sits directly on the card, where every theme guarantees AA contrast for it.
    // Theme.of registers a dependency, so this const widget repaints in the new colours on a theme switch.
    Theme.of(context);
    return Container(
      key: const Key('mt-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: CN.textDim.withValues(alpha: 0.45)),
      ),
      child: Text(tr('ترجمه‌ی ماشینی', '機械翻訳'), style: TextStyle(fontSize: 10, height: 1.4, color: CN.textDim, fontWeight: FontWeight.w600)),
    );
  }
}

/// Persian first, English beside it: side by side when there is room (≥ 520 px), English directly under the
/// Persian on a narrow phone. [fa] null → English only (no Persian for this word yet).
class FaEnGloss extends StatelessWidget {
  const FaEnGloss({
    super.key,
    required this.fa,
    required this.en,
    this.faSize = 14.5,
    this.enSize = 12.5,
    this.faMaxLines,
    this.enMaxLines,
    this.selectable = false,
    this.badge = true,
    this.faTrailing,
  });
  final String? fa;
  final String en;
  final double faSize, enSize;
  final int? faMaxLines, enMaxLines;
  final bool selectable;
  final bool badge;
  final Widget? faTrailing;

  static const wideMin = 520.0;

  @override
  Widget build(BuildContext context) {
    final showEn = fa == null || dictShowEnglish();
    final faStyle = TextStyle(fontSize: faSize, fontWeight: FontWeight.w600, color: CN.text, height: 1.55);
    final enStyle = TextStyle(fontSize: enSize, color: CN.textDim, height: 1.45);
    Widget text(String t, TextStyle st, int? lines) => selectable
        ? SelectableText(t, style: st, maxLines: lines)
        : Text(t, style: st, maxLines: lines, overflow: lines == null ? null : TextOverflow.ellipsis);
    final faPart = fa == null
        ? null
        : Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 2,
                    children: [text(fa!, faStyle, faMaxLines), if (badge) const MachineTranslationBadge()],
                  ),
                ),
                ?faTrailing,
              ],
            ),
          );
    final enPart = !showEn
        ? null
        : Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(width: double.infinity, child: text(en, enStyle, enMaxLines)),
          );
    if (faPart == null) return enPart!;
    if (enPart == null) return faPart;
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= wideMin
          ? Row(
              key: const Key('fa-en-wide'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: faPart),
                const SizedBox(width: 14),
                Expanded(flex: 4, child: enPart),
              ],
            )
          : Column(
              key: const Key('fa-en-narrow'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [faPart, const SizedBox(height: 2), enPart],
            ),
    );
  }
}

/// List row for an entry: headword, reading + romaji, then the meaning: Persian first (the offline machine
/// translation, or a cached AI meaning) with English beside or under it, and badges.
class EntryTile extends StatelessWidget {
  const EntryTile({super.key, required this.entry, required this.onTap, this.persian, this.trailing, this.index = 0});
  final EntrySummary entry;
  final VoidCallback onTap;
  /// Persian to show instead of the offline gloss (the cached AI meaning); falls back to [EntrySummary.glossFa].
  final String? persian;
  final Widget? trailing;
  final int index;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final fa = e.glossFa ?? persian;
    final tile = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressableCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        Text(e.headword, style: JaText.style(size: 22, weight: FontWeight.w700)),
                        if (e.kanji != null) Text(e.kana, style: JaText.style(size: 14, color: CN.textDim)),
                        if (e.romaji != null)
                          Text(
                            e.romaji!,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: CN.text, letterSpacing: 0.4),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  FaEnGloss(fa: fa, en: e.gloss, faMaxLines: 2, enMaxLines: 2),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (e.common) TagChip(tr('رایج', 'よく使う'), color: CN.accent, icon: Icons.star_rounded),
                      if (e.jlpt != null) TagChip(jlptLabel(e.jlpt!), color: CN.primary),
                    ],
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    // entrance only for the first screenful of results (rows scrolled into view appear at once)
    return index < 12 ? tile.animate(delay: (40 * index).ms).fadeIn(duration: 300.ms).slideX(begin: -0.04, end: 0, curve: Curves.easeOutCubic) : tile;
  }
}

/// Animated heart toggle.
class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.on, required this.onChanged, this.size = 26});
  final bool on;
  final ValueChanged<bool> onChanged;
  final double size;
  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: on ? tr('حذف از واژه‌های ذخیره‌شده', '保存した単語から外す') : tr('ذخیره در واژه‌های من', 'わたしの単語に保存'),
      onPressed: () => onChanged(!on),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        transitionBuilder: (c, a) => ScaleTransition(
          scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
          child: c,
        ),
        child: Icon(
          on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(on),
          color: on ? CN.primary : CN.textDim,
          size: size,
        ),
      ),
    );
  }
}

/// Fade + rise page route used inside the dictionary / academy.
Route<T> cnRoute<T>(Widget page) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 380),
  reverseTransitionDuration: const Duration(milliseconds: 260),
  pageBuilder: (c, a, s) => page,
  transitionsBuilder: cnPageTransition,
);

/// Bottom sheet: add/remove an entry to/from personal collections (and create a new one).
Future<void> showCollectionsSheet(BuildContext context, UserStore store, int entryId) {
  return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
    backgroundColor: CN.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (context) => _CollectionsSheet(store: store, entryId: entryId),
  );
}

class _CollectionsSheet extends StatefulWidget {
  const _CollectionsSheet({required this.store, required this.entryId});
  final UserStore store;
  final int entryId;
  @override
  State<_CollectionsSheet> createState() => _CollectionsSheetState();
}

class _CollectionsSheetState extends State<_CollectionsSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.store.collections();
    final mine = widget.store.collectionsOf(widget.entryId);
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 14, 18, sheetBottomInset(context, extra: 18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: CN.textFaint, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('مجموعه‌های من', 'わたしの単語帳'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (cols.isEmpty) Text(tr('هنوز مجموعه‌ای نساخته‌اید.', '単語帳はまだありません。'), style: TextStyle(color: CN.textDim)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in cols)
                  CheckboxListTile(
                    value: mine.contains(c.id),
                    activeColor: CN.primary,
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.name),
                    subtitle: Text(tr('${faDigits(c.count)} واژه', '${c.count} 語'), style: TextStyle(color: CN.textDim, fontSize: 12)),
                    onChanged: (v) => setState(() => widget.store.setInCollection(c.id, widget.entryId, v ?? false)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(hintText: tr('نام مجموعهٔ تازه (مثلاً: واژه‌های مانگا)', '新しい単語帳の名前（例：旅行の言葉）')),
                  onSubmitted: (_) => _create(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _create, child: Text(tr('ساخت', '形'))),
            ],
          ),
        ],
      ),
    );
  }

  void _create() {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    final id = widget.store.createCollection(n);
    widget.store.setInCollection(id, widget.entryId, true);
    _name.clear();
    setState(() {});
  }
}
