// «دانشنامه» (Persian side, /learn/ency — reads about JAPAN) and 「イラン事典《じてん》」 (Japanese side, /ja/learn/ency —
// reads about IRAN). A real browser over assets/content/ency.json v2 (docs/encyclopedia-schema.md):
//   home      — search box, category grid (icon, name, how many articles), the newest categories marked «جدید / 新»
//   list      — one category or a search result (name, reading, category, picture mark)
//   article   — name in its own script + reading (only from the source), words to hear, photo with author and
//               licence, the article's sections (from that language's Wikipedia, excerpted as written), the v1 facts
//               (history, science, law, risks), beliefs apart from facts, related articles, sources (CC BY-SA)
// Two sides, two screens, nothing of the other side's UI. No machine translation: the Persian side shows the
// Persian-Wikipedia text, the Japanese side the Japanese-Wikipedia text.
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton;
import '../learn/culture_screen.dart' show BeliefCard, EncyBeliefList, EncyBeliefsHeader, encyItems, encyBeliefs, encyLabel;
import '../learn/learn_pack.dart';
import '../learn/learn_widgets.dart';
import 'ency_body.dart';

/// Categories added with v2 (shown with the «جدید / 新» badge).
const kEncyNewCats = {
  'history', 'people', 'geography', 'religion', 'festivals', 'literature', 'arts', 'architecture', 'food-culture',
  'medicine', 'society', 'education', 'economy', 'language', 'science', 'sports', 'mythology',
};

const _catIcons = <String, IconData>{
  'food': Icons.restaurant_rounded,
  'sweet': Icons.cake_rounded,
  'drink': Icons.local_cafe_rounded,
  'remedy': Icons.spa_rounded,
  'smoke': Icons.smoking_rooms_rounded,
  'history_edu': Icons.history_edu_rounded,
  'person': Icons.person_rounded,
  'place': Icons.place_rounded,
  'temple_buddhist': Icons.temple_buddhist_rounded,
  'celebration': Icons.celebration_rounded,
  'menu_book': Icons.menu_book_rounded,
  'palette': Icons.palette_rounded,
  'account_balance': Icons.account_balance_rounded,
  'ramen_dining': Icons.ramen_dining_rounded,
  'healing': Icons.healing_rounded,
  'groups': Icons.groups_rounded,
  'school': Icons.school_rounded,
  'payments': Icons.payments_rounded,
  'translate': Icons.translate_rounded,
  'science': Icons.science_rounded,
  'sports_martial_arts': Icons.sports_martial_arts_rounded,
  'auto_stories': Icons.auto_stories_rounded,
};

IconData encyCatIcon(Map<String, dynamic> c) => _catIcons[c['icon']] ?? _catIcons[c['id']] ?? Icons.article_rounded;

/// Normalised search text: lower case, no ruby markup, Persian ي/ك → ی/ک, no ZWNJ / harakat, katakana → hiragana.
String encyNorm(String s) {
  var t = rubyBase(s).toLowerCase();
  t = t.replaceAll('ي', 'ی').replaceAll('ك', 'ک').replaceAll('ى', 'ی').replaceAll('\u200c', ' ').replaceAll(RegExp('[\u064b-\u065f\u0670]'), '');
  return String.fromCharCodes([for (final r in t.runes) (r >= 0x30a1 && r <= 0x30f6) ? r - 0x60 : r]);
}

/// Articles of [items] matching [q] (name, reading, original name, tags, summary); names first.
List<Map<String, dynamic>> encySearch(List<Map<String, dynamic>> items, String q, {required bool ja}) {
  final n = encyNorm(q.trim());
  if (n.isEmpty) return items;
  final byName = <Map<String, dynamic>>[], byText = <Map<String, dynamic>>[];
  for (final e in items) {
    final name = encyNorm('${e['name_fa']} ${e['name_ja']} ${e['name_kana'] ?? ''} ${e['name_orig'] ?? ''} ${e['r'] ?? ''} ${(e['tags'] as List? ?? const []).join(' ')}');
    if (name.contains(n)) {
      byName.add(e);
    } else if (encyNorm((ja ? e['ja'] : e['fa']) as String? ?? '').contains(n)) {
      byText.add(e);
    }
  }
  return [...byName, ...byText];
}

class EncyclopediaScreen extends StatelessWidget {
  const EncyclopediaScreen({super.key});
  @override
  Widget build(BuildContext context) => const EncyHome(ja: false);
}

class EncyclopediaScreenJa extends StatelessWidget {
  const EncyclopediaScreenJa({super.key});
  @override
  Widget build(BuildContext context) => const Directionality(textDirection: TextDirection.ltr, child: EncyHome(ja: true));
}

TextStyle _t(bool ja, double size, {FontWeight w = FontWeight.w400, Color? c, double? h}) =>
    (ja ? JaText.style(size: size, weight: w, color: c ?? CN.text) : TextStyle(fontSize: size, fontWeight: w, color: c ?? CN.text)).copyWith(height: h);

Widget _txt(String s, bool ja, TextStyle st, {int? maxLines}) => ja
    ? RubyLabel(s, style: st, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis)
    : BidiText(s, style: st, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis);

class EncyHome extends StatelessWidget {
  const EncyHome({super.key, required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          key: Key(ja ? 'ency-home-ja' : 'ency-home-fa'),
          appBar: AppBar(
            title: Text(ja ? 'イラン事典' : 'دانشنامه‌ی ژاپن', style: ja ? JaText.style(size: 18, weight: FontWeight.w700) : null),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(indicatorColor: CN.primary, tabs: [
              Tab(key: const Key('ency-articles-tab'), text: ja ? '記事' : 'مقاله‌ها'),
              Tab(key: const Key('ency-beliefs-tab'), text: ja ? '信じられていること' : 'باورها'),
            ]),
          ),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('ency'),
            builder: (context, pack) => TabBarView(children: [_Browser(pack: pack, ja: ja), EncyBeliefList(pack: pack, ja: ja)]),
          ),
        ),
      );
}

class _Browser extends StatefulWidget {
  const _Browser({required this.pack, required this.ja});
  final Map<String, dynamic> pack;
  final bool ja;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  String _q = '';
  String? _cat;

  @override
  Widget build(BuildContext context) {
    final ja = widget.ja;
    final pack = widget.pack;
    final all = encyItems(pack, ja: ja);
    final counts = <String, int>{};
    for (final e in all) {
      counts[e['cat'] as String] = (counts[e['cat'] as String] ?? 0) + 1;
    }
    final cats = [for (final c in maps(pack['cats'])) if ((counts[c['id']] ?? 0) > 0) c];
    final showList = _q.trim().isNotEmpty || _cat != null;
    final items = showList ? encySearch([for (final e in all) if (_cat == null || e['cat'] == _cat) e], _q, ja: ja) : const <Map<String, dynamic>>[];
    final header = <Widget>[
      _txt(
        ja ? 'イランの歴史《れきし》・人物《じんぶつ》・地理《ちり》・祭《まつ》り・文化《ぶんか》など ${all.length} 記事《きじ》。文はウィキペディア（CC BY-SA）から、そのまま引用《いんよう》しています。' : '${faDigitsAlways(all.length)} مقاله درباره‌ی تاریخ، چهره‌ها، جغرافیا، جشن‌ها و فرهنگ ژاپن. متن‌ها از ویکی‌پدیا (CC BY-SA) و همان‌طور که نوشته شده‌اند.',
        ja,
        _t(ja, 13, c: CN.textDim, h: 1.6),
      ),
      const SizedBox(height: 8),
      LearnSearch(key: const Key('ency-search'), onChanged: (v) => setState(() => _q = v), hint: ja ? '検索：ペルセポリス、ハーフェズ…' : 'جستجو: کیوتو، سامورایی، هایکو…'),
      if (_cat != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: InputChip(
            key: const Key('ency-cat-chip'),
            avatar: Icon(encyCatIcon(cats.firstWhere((c) => c['id'] == _cat, orElse: () => {'id': _cat})), size: 18),
            label: ja ? RubyLabel(encyLabel(pack, 'cats', _cat!, true), style: JaText.style(size: 13)) : Text(encyLabel(pack, 'cats', _cat!, false)),
            onDeleted: () => setState(() => _cat = null),
          ),
        ),
    ];
    if (!showList) {
      return ListView(
        padding: cnPagePadding(context, top: 10),
        children: [
          ...header,
          const SizedBox(height: 4),
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth > 900 ? 4 : (box.maxWidth > 560 ? 3 : 2);
            final w = (box.maxWidth - (cols - 1) * 8) / cols;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in cats)
                SizedBox(
                  width: w,
                  child: PressableCard(
                    key: Key('ency-cat-${c['id']}'),
                    onTap: () => setState(() => _cat = c['id'] as String),
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(encyCatIcon(c), color: CN.accentText, size: 24),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _txt((ja ? c['ja'] : c['fa']) as String, ja, _t(ja, 13.5, w: FontWeight.w800, h: 1.4), maxLines: 2),
                          Text(ja ? '${counts[c['id']]} 記事' : '${faDigitsAlways(counts[c['id']] ?? 0)} مقاله', style: _t(ja, 11.5, c: CN.textDim)),
                        ]),
                      ),
                      if (kEncyNewCats.contains(c['id'])) FeatureNewBadge(ja: ja),
                    ]),
                  ),
                ),
            ]);
          }),
        ],
      );
    }
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: header);
        if (i == items.length + 1) {
          return items.isEmpty
              ? Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(ja ? '見つかりませんでした' : 'چیزی پیدا نشد', key: const Key('ency-empty'), style: _t(ja, 14, c: CN.textDim))))
              : const SizedBox(height: 12);
        }
        return EncyListTile(entry: items[i - 1], pack: pack, ja: ja);
      },
    );
  }
}

class EncyListTile extends StatelessWidget {
  const EncyListTile({super.key, required this.entry, required this.pack, required this.ja});
  final Map<String, dynamic> entry, pack;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final title = (ja ? e['name_ja'] : e['name_fa']) as String;
    final sub = ja ? (e['name_fa'] as String? ?? '') : ((e['name_orig'] as String?) ?? (e['name_ja'] as String? ?? ''));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PressableCard(
        key: Key('ency-${e['id']}'),
        onTap: () => openEncyArticle(context, e, pack, ja: ja),
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: _txt(title, ja, _t(ja, 15.5, w: FontWeight.w800, h: 1.4), maxLines: 2)),
                NewBadge(item: e, ja: ja),
              ]),
              if (sub.isNotEmpty && sub != title)
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.textDim, fontFamilyFallback: const [CN.jaFont, 'Noto Sans JP'])),
              const SizedBox(height: 4),
              _txt((ja ? e['ja'] : e['fa']) as String? ?? '', ja, _t(ja, 12.5, c: CN.textDim, h: 1.5), maxLines: 2),
            ]),
          ),
          if ((e['images'] as List? ?? const []).isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Icon(Icons.photo_rounded, size: 18, color: CN.textFaint)),
          if ((e['beliefs'] as List? ?? const []).isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.auto_awesome_rounded, size: 16, color: CN.accent)),
        ]),
      ),
    );
  }
}

void openEncyArticle(BuildContext context, Map<String, dynamic> e, Map<String, dynamic> pack, {required bool ja}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ja ? Directionality(textDirection: TextDirection.ltr, child: EncyEntryScreen(entry: e, pack: pack, ja: true)) : EncyEntryScreen(entry: e, pack: pack, ja: false),
  ));
}

class EncyEntryScreen extends StatefulWidget {
  const EncyEntryScreen({super.key, required this.entry, required this.pack, required this.ja});
  final Map<String, dynamic> entry, pack;
  final bool ja;
  @override
  State<EncyEntryScreen> createState() => _EncyEntryScreenState();
}

class _EncyEntryScreenState extends State<EncyEntryScreen> {
  late final Future<List<Map<String, dynamic>>> _body = widget.entry['body'] == true ? EncyBodies.of(widget.entry['id'] as String) : Future.value(const <Map<String, dynamic>>[]);

  bool get ja => widget.ja;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final pack = widget.pack;
    String? f(String k) {
      final v = e[ja ? '${k}_ja' : '${k}_fa'] as String?;
      return (v == null || v.isEmpty) ? null : v;
    }

    Widget body(String s) => ja ? RubyLabel(s, style: JaText.style(size: 14.5).copyWith(height: 1.6)) : BidiText(s, style: TextStyle(fontSize: 14.5, height: 1.8, color: CN.text));
    Widget box(IconData icon, String title, String text, Color c) => Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(16), border: Border.all(color: c.withValues(alpha: 0.35))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Icon(icon, size: 18, color: c), const SizedBox(width: 6), Expanded(child: Text(title, style: _t(ja, 15, w: FontWeight.w800, c: c)))]),
            const SizedBox(height: 6),
            body(text),
          ]),
        );
    final beliefs = [for (final b in maps(e['beliefs'])) if (!ja || (b['ja'] as String? ?? '').isNotEmpty) b];
    final name = (ja ? e['name_ja'] : e['name_fa']) as String;
    final other = ja ? e['name_fa'] as String? : ((e['name_orig'] as String?) ?? e['name_ja'] as String?);
    final reading = (e['name_kana'] as String?) ?? '';
    final images = maps(e['images']);
    final terms = maps(e['terms']);
    final byId = {for (final x in maps(pack['items'])) x['id'] as String: x};
    final related = [for (final r in (e['related'] as List? ?? const [])) ?byId[r]];
    final shownRelated = [for (final r in related) if (encyItems({'items': [r]}, ja: ja).isNotEmpty) r];
    return Scaffold(
      key: Key('ency-article-${e['id']}'),
      appBar: AppBar(title: Text(rubyBase(name), style: ja ? JaText.style(size: 17, weight: FontWeight.w700) : null), actions: const [VoiceMenuButton()]),
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        Row(children: [
          Expanded(child: ja ? RubyLabel(name, style: JaText.style(size: 21, weight: FontWeight.w800).copyWith(height: 1.5)) : BidiText(name, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: CN.accentText))),
          if (ja)
            SpeakButton(size: 38, tooltip: '再生', request: () => SpeakRequest((e['name_fa'] as String).split('(').first.trim(), lang: 'fa'))
          else if (e['origin'] == 'jp')
            SpeakButton(size: 38, request: () => SpeakRequest(rubyBase((e['name_orig'] as String?) ?? e['name_ja'] as String))),
        ]),
        Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (other != null && other.isNotEmpty && other != name)
            Text(other, textDirection: ja ? TextDirection.rtl : TextDirection.ltr, style: TextStyle(fontFamily: ja ? CN.faFont : null, fontFamilyFallback: const [CN.jaFont, 'Noto Sans JP'], fontSize: 16, color: CN.textDim)),
          if (reading.isNotEmpty) Text(reading, style: JaText.style(size: 13.5, color: CN.textDim)),
          if ((e['r'] as String? ?? '').isNotEmpty) RomanText(e['r'] as String, style: TextStyle(fontSize: 13, color: CN.accentText, fontWeight: FontWeight.w700)),
          TagChip(rubyBase(encyLabel(pack, 'cats', e['cat'] as String, ja))),
        ]),
        if (terms.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, t) in terms.indexed)
              ActionChip(
                key: Key('ency-term-$i'),
                avatar: Icon(Icons.volume_up_rounded, size: 16, color: CN.audio),
                label: Text('${t['t']}${(t['k'] ?? '') != '' ? '（${t['k']}）' : ''}', style: TextStyle(fontFamilyFallback: const [CN.jaFont, 'Noto Sans JP'], color: CN.text)),
                onPressed: () => VoiceService.maybe?.speak(SpeakRequest(t['lang'] == 'fa' ? t['t'] as String : ((t['k'] as String?) ?? t['t'] as String), lang: t['lang'] == 'fa' ? 'fa' : 'ja', key: 'ency-term-${e['id']}-$i')),
              ),
          ]),
        ],
        for (final im in images.take(1)) EncyImage(image: im, ja: ja),
        const SizedBox(height: 8),
        body((ja ? e['ja'] : e['fa']) as String? ?? ''),
        if (f('hist') != null) box(Icons.history_edu_rounded, ja ? '歴史' : 'تاریخچه', f('hist')!, CN.primary),
        if (f('evidence') != null) box(Icons.science_rounded, ja ? '科学でわかっていること' : 'علم چه می‌گوید', f('evidence')!, CN.textDim),
        if (f('legal') != null) box(Icons.gavel_rounded, ja ? '法律' : 'قانون', f('legal')!, CN.accent),
        if (f('risk') != null) box(Icons.health_and_safety_rounded, ja ? '危険・注意' : 'خطرها', f('risk')!, CN.error),
        if (f('med') != null) box(Icons.medication_rounded, ja ? '薬について' : 'درباره‌ی دارو', f('med')!, CN.error),
        if (f('halal') != null) box(Icons.restaurant_menu_rounded, ja ? '食べられない人へ' : 'حلال/رژیم', f('halal')!, CN.accent),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _body,
          builder: (context, snap) {
            if (e['body'] != true) return const SizedBox.shrink();
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CNLoader(size: 20)));
            final secs = sectionsFor(snap.data!, ja: ja);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, s) in secs.indexed)
                Container(
                  key: Key('ency-section-$i'),
                  margin: const EdgeInsets.only(top: 10),
                  decoration: CN.card(),
                  clipBehavior: Clip.antiAlias,
                  // its own Material: the tile's ink paints above the card colour, not behind it
                  child: Material(
                    type: MaterialType.transparency,
                    child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: i == 0,
                      maintainState: true,
                      title: _txt(((ja ? s['title_ja'] : s['title_fa']) as String?) ?? '', ja, _t(ja, 15, w: FontWeight.w800, c: CN.accentText, h: 1.4)),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      children: [
                        for (final para in ((ja ? s['ja'] : s['fa']) as String).split('\n\n'))
                          if (para.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(width: double.infinity, child: body(para.trim()))),
                      ],
                    ),
                  ),
                  ),
                ),
            ]);
          },
        ),
        if (beliefs.isNotEmpty) ...[
          const SizedBox(height: 14),
          EncyBeliefsHeader(ja: ja),
          for (final b in beliefs) BeliefCard(belief: b, pack: pack, ja: ja),
        ],
        if (shownRelated.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(ja ? '関連《かんれん》する記事' : 'مقاله‌های مرتبط', style: _t(ja, 14, w: FontWeight.w800, c: CN.accentText)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in shownRelated)
              ActionChip(
                key: Key('ency-related-${r['id']}'),
                avatar: const Icon(Icons.link_rounded, size: 16),
                label: ja ? RubyLabel(r['name_ja'] as String, style: JaText.style(size: 13)) : Text(r['name_fa'] as String),
                onPressed: () => openEncyArticle(context, r, pack, ja: ja),
              ),
          ]),
        ],
        const SizedBox(height: 12),
        Align(alignment: AlignmentDirectional.centerStart, child: AskAiButton(item: AssistantContext(kind: 'other', title: rubyBase(name), text: rubyBase((ja ? e['ja'] : e['fa']) as String? ?? '')))),
        SourcesCard(sources: maps(e['sources']), ja: ja),
      ]),
    );
  }
}

/// The article photo (remote, shown only online) with its author and licence; nothing when it cannot load.
class EncyImage extends StatelessWidget {
  const EncyImage({super.key, required this.image, required this.ja});
  final Map<String, dynamic> image;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final url = image['url'] as String? ?? '';
    final file = image['file'] as String?;
    final cap = (ja ? image['caption_ja'] : image['caption_fa']) as String? ?? '';
    final credit = '${ja ? '写真' : 'عکس'}: ${image['author']} · ${image['license']}';
    // decoded at the width it is shown at (article photos from Commons can be several thousand pixels wide)
    final mq = MediaQuery.maybeOf(context);
    final cw = mq == null ? null : (math.min(mq.size.width, 900) * mq.devicePixelRatio).round();
    final pic = file != null
        ? Image.asset('assets/$file', fit: BoxFit.cover, cacheWidth: cw, errorBuilder: (_, _, _) => const SizedBox.shrink())
        : Image.network(url, fit: BoxFit.cover, cacheWidth: cw, errorBuilder: (_, _, _) => const SizedBox.shrink(), loadingBuilder: (c, w, p) => p == null ? w : const SizedBox(height: 180, child: Center(child: CNLoader(size: 18))));
    return Container(
      key: const Key('ency-image'),
      margin: const EdgeInsets.only(top: 10),
      decoration: CN.card(),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: pic),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (cap.isNotEmpty) _txt(cap, ja, _t(ja, 12.5, w: FontWeight.w700)),
            Text(credit, key: const Key('ency-image-credit'), textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, color: CN.textDim)),
            if ((image['source_url'] as String? ?? '').isNotEmpty)
              Directionality(textDirection: TextDirection.ltr, child: SelectableText(image['source_url'] as String, style: TextStyle(fontSize: 10.5, color: CN.textFaint))),
          ]),
        ),
      ]),
    );
  }
}

/// Helper for tests and the exam builder: the visible beliefs of a side.
List<(Map<String, dynamic>, Map<String, dynamic>)> encySideBeliefs(Map<String, dynamic> pack, {required bool ja}) => encyBeliefs(pack, ja: ja);
