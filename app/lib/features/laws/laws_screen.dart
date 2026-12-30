// «قوانین ژاپن» (Persian-speaker side, Persian UI, RTL) and 「イランの法律《ほうりつ》」 (Japanese-speaker side, plain
// Japanese with furigana, LTR): everyday laws for residents and visitors, in plain words with an example, the real
// penalties, the other country's rule as a short comparison, the articles, official sources and the date each source
// was last read by a person. Two separate screens and two packs (assets/content/laws_fa.json = Japan's laws in
// Persian, laws_ja.json = Iran's laws in Japanese; built by tools/laws/build_laws.py from data/laws). Neither shows
// the other side's text and neither has a switch. Server updates (GET /v1/packs/academy-laws-fa|ja) merge by id
// through LearnPacks and get a «جدید / 新» badge, as do entries whose rule changed recently (`updated`).
import 'package:flutter/material.dart';

import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton;

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../learn/learn_pack.dart';
import '../learn/learn_widgets.dart';

const _catIcons = <String, IconData>{
  'emergency': Icons.emergency_rounded,
  'flight_land': Icons.flight_land_rounded,
  'local_police': Icons.local_police_rounded,
  'work': Icons.work_rounded,
  'directions_car': Icons.directions_car_rounded,
  'no_drinks': Icons.no_drinks_rounded,
  'cake': Icons.cake_rounded,
  'wifi': Icons.wifi_rounded,
  'home': Icons.home_rounded,
  'receipt_long': Icons.receipt_long_rounded,
  'shopping_bag': Icons.shopping_bag_rounded,
  'family_restroom': Icons.family_restroom_rounded,
  'gpp_maybe': Icons.gpp_maybe_rounded,
  'payments': Icons.payments_rounded,
  'luggage': Icons.luggage_rounded,
  'groups': Icons.groups_rounded,
};

/// How long an entry whose rule changed (`updated`) keeps its «جدید / 新» badge.
const kLawNewDays = 60;

/// Entries of a pack with `_new` set for recent changes (server updates already carry `_new` from LearnPacks).
List<Map<String, dynamic>> lawEntries(Map<String, dynamic> pack, {DateTime? now}) {
  final today = now ?? DateTime.now();
  return [
    for (final e in maps(pack['entries']))
      () {
        final u = DateTime.tryParse(e['updated'] as String? ?? '');
        final recent = e['changed'] == true && u != null && today.difference(u).inDays <= kLawNewDays;
        return (recent && e['_new'] != true) ? {...e, '_new': true} : e;
      }(),
  ];
}

/// Search key: title, summary, body, terms, refs (ruby readings dropped and kept, so kana search works too).
String lawSearchKey(Map<String, dynamic> e) {
  final parts = <String>[
    e['title'] as String? ?? '',
    e['summary'] as String? ?? '',
    ...((e['body'] as List?) ?? const []).cast<String>(),
    for (final t in maps(e['terms'])) '${t['t']} ${t['e']}',
    e['refs'] as String? ?? '',
  ].join(' ');
  return '${rubyBase(parts)} ${kanaOnly(parts)}'.toLowerCase();
}

Color lawSeverityColor(String s) => switch (s) {
  'death' => CN.error,
  'prison' => CN.error,
  'fine' => CN.warning,
  'warning' => CN.accent,
  _ => CN.textDim,
};

String lawSeverityLabel(String s, bool ja) => ja
    ? switch (s) {
        'death' => '死刑《しけい》もある',
        'prison' => '拘禁刑《こうきんけい》',
        'fine' => '罰金《ばっきん》',
        'warning' => '注意《ちゅうい》',
        _ => '知《し》っておく',
      }
    : switch (s) {
        'death' => 'تا اعدام',
        'prison' => 'حبس',
        'fine' => 'جریمه',
        'warning' => 'هشدار',
        _ => 'دانستنی',
      };

IconData lawSeverityIcon(String s) => switch (s) {
  'death' || 'prison' => Icons.gavel_rounded,
  'fine' => Icons.payments_rounded,
  'warning' => Icons.warning_amber_rounded,
  _ => Icons.info_outline_rounded,
};

// ───────────────────────────── screens ─────────────────────────────

/// Persian-speaker side: Japan's laws explained in Persian.
class LawsScreen extends StatelessWidget {
  const LawsScreen({super.key});
  @override
  Widget build(BuildContext context) => const _Laws(ja: false);
}

/// Japanese-speaker side: Iran's laws explained in Japanese with furigana.
class LawsScreenJa extends StatelessWidget {
  const LawsScreenJa({super.key});
  @override
  Widget build(BuildContext context) => const Directionality(textDirection: TextDirection.ltr, child: _Laws(ja: true));
}

class _Laws extends StatelessWidget {
  const _Laws({required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: ja ? RubyLabel('イランの法律《ほうりつ》', style: JaText.style(size: 18, weight: FontWeight.w700).copyWith(height: 1.4)) : const Text('قوانین ژاپن'),
    ),
    body: PackBuilder(
      revision: LearnPacks.revision,
      load: () => LearnPacks.load(ja ? 'laws_ja' : 'laws_fa'),
      builder: (context, pack) => LawsList(pack: pack, ja: ja),
    ),
  );
}

class LawsList extends StatefulWidget {
  const LawsList({super.key, required this.pack, required this.ja, this.now});
  final Map<String, dynamic> pack;
  final bool ja;
  final DateTime? now;
  @override
  State<LawsList> createState() => _LawsListState();
}

class _LawsListState extends State<LawsList> {
  String _q = '';
  String? _cat;

  @override
  Widget build(BuildContext context) {
    final ja = widget.ja;
    final all = lawEntries(widget.pack, now: widget.now);
    final q = _q.trim().toLowerCase();
    final items = [
      for (final e in all)
        if ((_cat == null || e['cat'] == _cat) && (q.isEmpty || lawSearchKey(e).contains(q))) e,
    ];
    final cats = maps(widget.pack['cats']);
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon, Key? key}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
      child: FilterChip(
        key: key,
        avatar: icon == null ? null : Icon(icon, size: 16, color: on ? CN.onPrimary : CN.accent),
        label: ja ? RubyLabel(label, style: JaText.style(size: 13).copyWith(height: 1.45)) : Text(label, style: const TextStyle(fontSize: 13)),
        selected: on,
        onSelected: (_) => tap(),
      ),
    );
    return ListView.builder(
      key: const Key('laws-list'),
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 1 + (items.isEmpty ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(ja: ja, count: all.length),
              const SizedBox(height: 10),
              _NoteLine(text: widget.pack['note'] as String? ?? '', ja: ja),
              const SizedBox(height: 10),
              LearnSearch(
                onChanged: (v) => setState(() => _q = v),
                hint: ja ? plainRuby('検索《けんさく》：ビザ、お酒《さけ》、運転《うんてん》…') : 'جستجو: ویزا، الکل، رانندگی، اجاره…',
              ),
              // one scrolling row, so the first entries are visible without scrolling past 16 chips
              SingleChildScrollView(
                key: const Key('laws-cats'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    chip(ja ? 'すべて' : 'همه', _cat == null, () => setState(() => _cat = null), key: const Key('laws-cat-all')),
                    for (final c in cats)
                      chip(
                        c['title'] as String,
                        _cat == c['id'],
                        () => setState(() => _cat = _cat == c['id'] ? null : c['id'] as String),
                        icon: _catIcons[c['icon']],
                        key: Key('laws-cat-${c['id']}'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
            ],
          );
        }
        if (items.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: ja
                ? RubyLabel(
                    '見《み》つかりませんでした。',
                    textAlign: TextAlign.center,
                    style: JaText.style(size: 14, color: CN.textDim),
                  )
                : Text(
                    'چیزی پیدا نشد.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: CN.textDim),
                  ),
          );
        }
        final e = items[i - 1];
        return _EntryTile(entry: e, ja: ja).stagger((i - 1) % 12);
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.ja, required this.count});
  final bool ja;
  final int count;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: CN.card(glow: CN.primary),
    child: Row(
      children: [
        Text(
          ja ? 'ق' : '法',
          style: ja
              ? TextStyle(fontFamily: CN.faFont, fontSize: 40, fontWeight: FontWeight.w800, color: CN.primary)
              : JaText.style(size: 42, weight: FontWeight.w700, color: CN.primary),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ja
                  ? RubyLabel(
                      '暮《く》らしと旅行《りょこう》のイランの決《き》まり',
                      style: JaText.style(size: 17, weight: FontWeight.w800, color: CN.accentText).copyWith(height: 1.45),
                    )
                  : Text(
                      'قانون‌های روزمره‌ی ژاپن',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: CN.accentText),
                    ),
              const SizedBox(height: 4),
              ja
                  ? RubyLabel(
                      '$count項目《こうもく》。やさしい言葉《ことば》と例《れい》、本当《ほんとう》の罰《ばつ》、日本《にほん》とのちがい、公式《こうしき》の出典《しゅってん》。',
                      style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5),
                    )
                  : Text(
                      '${faDigits(count)} موضوع؛ به زبان ساده با مثال، مجازات واقعی، مقایسه با ایران و منبع رسمی.',
                      style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.5),
                    ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.text, required this.ja});
  final String text;
  final bool ja;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.balance_rounded, size: 16, color: CN.textDim),
      const SizedBox(width: 6),
      Expanded(
        child: ja
            ? RubyLabel(text, style: JaText.style(size: 12, color: CN.textDim).copyWith(height: 1.5))
            : Text(text, style: TextStyle(fontSize: 12, color: CN.textDim, height: 1.6)),
      ),
    ],
  );
}

class LawSeverityChip extends StatelessWidget {
  const LawSeverityChip({super.key, required this.severity, required this.ja});
  final String severity;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final c = lawSeverityColor(severity);
    final label = lawSeverityLabel(severity, ja);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(lawSeverityIcon(severity), size: 13, color: c),
          const SizedBox(width: 4),
          ja
              ? RubyLabel(
                  label,
                  style: JaText.style(size: 11.5, weight: FontWeight.w700, color: c).copyWith(height: 1.3),
                )
              : Text(
                  label,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c),
                ),
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.ja});
  final Map<String, dynamic> entry;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final title = e['title'] as String;
    final summary = e['summary'] as String;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressableCard(
        key: Key('law-${e['id']}'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ja
                ? Directionality(
                    textDirection: TextDirection.ltr,
                    child: LawEntryScreen(entry: e, ja: true),
                  )
                : LawEntryScreen(entry: e, ja: false),
          ),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ja
                      ? RubyLabel(title, style: JaText.style(size: 16, weight: FontWeight.w800).copyWith(height: 1.5))
                      : BidiText(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                ),
                NewBadge(item: e, ja: ja),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                LawSeverityChip(severity: e['severity'] as String, ja: ja),
                if (e['status'] == 'pending_change') TagChip(ja ? 'へんこう予定' : 'تغییر در راه', color: CN.accent, icon: Icons.update_rounded),
              ],
            ),
            const SizedBox(height: 6),
            ja
                ? RubyLabel(
                    summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5),
                  )
                : BidiText(
                    summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.6),
                  ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────── detail ─────────────────────────────

class LawEntryScreen extends StatelessWidget {
  const LawEntryScreen({super.key, required this.entry, required this.ja});
  final Map<String, dynamic> entry;
  final bool ja;

  Widget _t(String s, {double size = 14.5, FontWeight w = FontWeight.w400, Color? color, double h = 1.75}) => ja
      ? RubyLabel(
          s,
          style: JaText.style(size: size, weight: w, color: color ?? CN.text).copyWith(height: h - 0.2),
        )
      : BidiText(
          s,
          style: TextStyle(fontSize: size, fontWeight: w, color: color ?? CN.text, height: h),
        );

  Widget _section(IconData icon, String title, List<Widget> children, Color c, {Key? key}) => Container(
    key: key,
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: c.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(width: 6),
            Expanded(
              child: _t(title, size: 15, w: FontWeight.w800, color: c, h: 1.5),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final title = e['title'] as String;
    final cmp = e['compare'] as Map?;
    final pending = e['pending'] as Map?;
    final history = maps(e['history']);
    final terms = maps(e['terms']);
    final sources = maps(e['sources']);
    String d(String s) => ja ? s : faDigits(s);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          rubyBase(title),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ja ? JaText.style(size: 17, weight: FontWeight.w700) : null,
        ),
      ),
      body: ListView(
        key: Key('law-detail-${e['id']}'),
        padding: cnPagePadding(context, top: 10),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _t(title, size: 21, w: FontWeight.w900, color: CN.accentText, h: 1.5),
              ),
              NewBadge(item: e, ja: ja),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LawSeverityChip(severity: e['severity'] as String, ja: ja),
              if (e['effective'] != null) TagChip('${ja ? '施行《しこう》' : 'اجرا از'} ${d(e['effective'] as String)}', icon: Icons.event_rounded),
            ],
          ),
          const SizedBox(height: 10),
          _t(e['summary'] as String, size: 15.5, w: FontWeight.w700, h: 1.7),
          if (pending != null)
            _section(
              Icons.update_rounded,
              ja ? '変《か》わる予定《よてい》' : 'تغییر در راه',
              [_t(pending['text'] as String, size: 14)],
              CN.accent,
              key: const Key('law-pending'),
            ),
          const SizedBox(height: 6),
          for (final p in ((e['body'] as List?) ?? const []).cast<String>()) Padding(padding: const EdgeInsets.only(top: 8), child: _t(p)),
          _section(Icons.lightbulb_outline_rounded, ja ? 'たとえば' : 'مثال', [_t(e['example'] as String, size: 14)], CN.accent, key: const Key('law-example')),
          if (terms.isNotEmpty)
            _section(Icons.translate_rounded, ja ? '言葉《ことば》の説明《せつめい》' : 'واژه‌ها', [
              for (final t in terms)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: ja
                      ? RubyLabel('${t['t']}：${t['e']}', style: JaText.style(size: 13.5, color: CN.text).copyWith(height: 1.5))
                      : BidiText('${t['t']}: ${t['e']}', style: TextStyle(fontSize: 13.5, color: CN.text, height: 1.6)),
                ),
            ], CN.textDim),
          if (cmp != null)
            _section(
              Icons.compare_arrows_rounded,
              ja ? '日本《にほん》では' : 'در ایران چطور است؟',
              [
                _t(cmp['title'] as String, size: 14.5, w: FontWeight.w800),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: LawSeverityChip(severity: cmp['severity'] as String, ja: ja),
                ),
                const SizedBox(height: 6),
                _t(cmp['summary'] as String, size: 14),
                const SizedBox(height: 6),
                for (final s in maps(cmp['sources']))
                  Text(
                    '• ${s['title']}',
                    style: TextStyle(fontSize: 11.5, color: CN.textDim, fontFamily: ja ? CN.jaFont : CN.faFont),
                  ),
              ],
              CN.primary,
              key: const Key('law-compare'),
            ),
          if (history.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: CN.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: CN.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  key: const Key('law-history'),
                  leading: Icon(Icons.history_rounded, color: CN.textDim),
                  title: _t(ja ? '前《まえ》の決《き》まり' : 'قانون قبلی', size: 14.5, w: FontWeight.w800, h: 1.4),
                  childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final h in history) ...[
                      Text('${d(h['effective'] as String)} – ${d(h['until'] as String)}', style: TextStyle(fontSize: 12, color: CN.textDim)),
                      _t(h['summary'] as String, size: 13.5, w: FontWeight.w700),
                      for (final b in ((h['body'] as List?) ?? const []).cast<String>())
                        Padding(padding: const EdgeInsets.only(top: 4), child: _t(b, size: 13.5)),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
          _section(Icons.article_outlined, ja ? '法律《ほうりつ》の条文《じょうぶん》' : 'مواد قانون', [
            ja
                ? Text(e['refs'] as String, style: JaText.style(size: 13, color: CN.text).copyWith(height: 1.5))
                : BidiText(e['refs'] as String, style: TextStyle(fontSize: 13, color: CN.text, height: 1.6)),
          ], CN.textDim),
          const SizedBox(height: 12),
          // «از هوش مصنوعی بپرس» / 「AIに聞く」: this entry preloaded in the side's AI screen (general info, not legal advice)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AskAiButton(item: AssistantContext(kind: 'law', title: rubyBase(title), text: rubyBase(e['summary'] as String? ?? ''))),
          ),
          _LawSources(sources: sources, ja: ja, checked: e['checked'] as String? ?? ''),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _LawSources extends StatelessWidget {
  const _LawSources({required this.sources, required this.ja, required this.checked});
  final List<Map<String, dynamic>> sources;
  final bool ja;
  final String checked;
  @override
  Widget build(BuildContext context) {
    final dd = ja ? checked : faDigits(checked);
    return Container(
      key: const Key('law-sources'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 18, color: CN.accent),
              const SizedBox(width: 6),
              Expanded(
                child: ja
                    ? RubyLabel(
                        '出典《しゅってん》',
                        style: JaText.style(size: 15, weight: FontWeight.w900, color: CN.accentText).copyWith(height: 1.4),
                      )
                    : Text(
                        'منبع‌ها',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: CN.accentText),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          ja
              ? RubyLabel('最後《さいご》に確認《かくにん》した日《ひ》：$dd', style: JaText.style(size: 12, color: CN.textDim).copyWith(height: 1.4))
              : Text('آخرین بررسی: \u2066$dd\u2069', style: TextStyle(fontSize: 12, color: CN.textDim)),
          for (final s in sources)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              s['title'] as String? ?? '',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: CN.text,
                                fontFamily: ja ? CN.jaFont : CN.faFont,
                                fontFamilyFallback: [ja ? CN.faFont : CN.jaFont],
                              ),
                            ),
                            if (s['official'] == true) TagChip(ja ? 'こうしき' : 'رسمی', color: CN.success, icon: Icons.verified_rounded),
                          ],
                        ),
                        Text(
                          s['publisher'] as String? ?? '',
                          style: TextStyle(fontSize: 11.5, color: CN.textDim, fontFamily: CN.jaFont, fontFamilyFallback: const [CN.faFont]),
                        ),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: SelectableText(s['url'] as String? ?? '', style: TextStyle(fontSize: 11, color: CN.textDim)),
                        ),
                      ],
                    ),
                  ),
                  CopyButton(text: s['url'] as String? ?? '', label: ja ? 'コピー' : 'کپی', compact: true),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
