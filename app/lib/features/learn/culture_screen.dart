// «پل فرهنگی» (Persian-speaker side, Persian UI, RTL) and 「文化《ぶんか》の橋《はし》」 (Japanese-speaker side, Japanese
// UI with furigana, LTR): Iran and Japan side by side — taarof vs enryo, addressing people, formal/friendly speech,
// greetings, home visits, table manners, saying no, new year, baths (assets/content/culture.json,
// with the Cooking tile «آشپزی ژاپنی» / 「イラン料理」 first, features/cooking;
// tools/academy/src/culture.py). Two separate screens; neither shows the other side's text or has a switch.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../../core/mode/app_side.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../cooking/cooking_screen.dart' show CookingTile;
import 'learn_pack.dart';
import 'learn_widgets.dart';

const _icons = <String, IconData>{
  'handshake': Icons.handshake_rounded,
  'badge': Icons.badge_rounded,
  'forum': Icons.forum_rounded,
  'waving_hand': Icons.waving_hand_rounded,
  'home': Icons.home_rounded,
  'restaurant': Icons.restaurant_rounded,
  'block': Icons.block_rounded,
  'celebration': Icons.celebration_rounded,
  'hot_tub': Icons.hot_tub_rounded,
};

// ───────────────────────────── Persian-speaker side ─────────────────────────────

class CultureScreen extends StatelessWidget {
  const CultureScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('پل فرهنگی ایران و ژاپن'), actions: const [VoiceMenuButton()]),
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: () => LearnPacks.load('culture'),
          builder: (context, pack) {
            final ts = maps(pack['topics']);
            return ListView.builder(
              padding: cnPagePadding(context, top: 10),
              itemCount: ts.length + 3,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return const LearnHeader(
                    glyph: '橋',
                    title: 'ایران و ژاپن، کنار هم',
                    text: 'خیلی از رفتارها در دو کشور شبیه‌اند ولی جزئیاتشان فرق دارد. هر کارت می‌گوید در ایران چطور است، در ژاپن چطور، و چه نکته‌ای را یادت باشد.',
                  ).stagger(0);
                }
                if (i == 1) return const CookingTile(ja: false);
                if (i == 2) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: LearnTile(
                      glyph: '百',
                      title: 'دانشنامه: غذا، نوشیدنی، طب سنتی، دخانیات',
                      subtitle: 'واقعیت‌ها، تاریخچه، قانون و خطرها؛ باورها جدا',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EncyclopediaScreen())),
                    ),
                  );
                }
                final t = ts[i - 3];
                return LearnTile(
                  glyph: t['glyph'] as String,
                  title: t['title_fa'] as String,
                  subtitle: t['compare_fa'] as String,
                  badge: NewBadge(item: t),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CultureTopicScreen(topic: t))),
                ).stagger((i - 2) % 12);
              },
            );
          },
        ),
      );
}

class CultureTopicScreen extends StatelessWidget {
  const CultureTopicScreen({super.key, required this.topic});
  final Map<String, dynamic> topic;
  @override
  Widget build(BuildContext context) {
    final t = topic;
    Widget side(String flag, String title, String text, Color c) => Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
            border: BorderDirectional(start: BorderSide(color: c, width: 4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: c)),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(fontSize: 14.5, height: 1.75, color: CN.text)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(t['title_fa'] as String), actions: const [VoiceMenuButton()]),
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        Row(children: [
          Icon(_icons[t['icon']] ?? Icons.public_rounded, color: CN.primary, size: 30),
          const SizedBox(width: 10),
          Expanded(child: Text(t['title_fa'] as String, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: CN.accentText))),
          NewBadge(item: t),
        ]),
        side('ایران', 'در ایران', t['iran_fa'] as String, CN.success),
        side('ژاپن', 'در ژاپن', t['japan_fa'] as String, CN.primary),
        const SizedBox(height: 10),
        GoldNote(title: 'فرقِ اصلی', text: t['compare_fa'] as String, icon: Icons.compare_arrows_rounded),
        for (final tip in (t['tips_fa'] as List).cast<String>()) Padding(padding: const EdgeInsets.only(top: 6), child: _Tip(text: tip)),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
          child: Text('جمله‌های به‌دردبخور', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CN.accentText)),
        ),
        for (final e in maps(t['ex_ja'])) LearnExample(e),
        const RelatedSideLinks(ids: ['proverbs', 'kinaye']),
        SourcesCard(sources: maps(t['sources'])),
      ]),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.text, this.ja = false});
  final String text;
  final bool ja;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.check_circle_rounded, size: 18, color: CN.success)),
        const SizedBox(width: 8),
        Expanded(child: ja ? RubyLabel(text, style: JaText.style(size: 14.5).copyWith(height: 1.5)) : Text(text, style: TextStyle(fontSize: 14, height: 1.6, color: CN.text))),
      ]);
}

// ───────────────────────────── Japanese-speaker side ─────────────────────────────

/// 「イラン文化《ぶんか》ガイド」: Japanese UI; Iran explained for Japanese speakers, Persian phrases to learn.
class CultureScreenJa extends StatelessWidget {
  const CultureScreenJa({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(title: Text('イランと日本の文化', style: JaText.style(size: 18, weight: FontWeight.w700)), actions: const [VoiceMenuButton()]),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('culture'),
            builder: (context, pack) {
              final ts = maps(pack['topics']);
              return ListView.builder(
                padding: cnPagePadding(context, top: 10),
                itemCount: ts.length + 3,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: CN.card(glow: CN.primary),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        RubyLabel('イラン文化《ぶんか》ガイド', style: JaText.style(size: 19, weight: FontWeight.w800).copyWith(height: 1.5)),
                        const SizedBox(height: 6),
                        RubyLabel('イランの習慣《しゅうかん》を、日本とくらべてやさしく説明《せつめい》します。使《つか》えるペルシア語《ご》のフレーズもあります。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
                      ]),
                    ).stagger(0);
                  }
                  if (i == 1) return const CookingTile(ja: true);
                  if (i == 2) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: LearnTile(
                        glyph: '百',
                        jaTitle: true,
                        title: 'イランの食《た》べ物《もの》・飲《の》み物《もの》百科'.replaceAll(RegExp(r'《[^》]*》'), ''),
                        subtitle: '料理、おかし、お茶、伝統の薬、たばこ（事実と、信じられていること）',
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EncyclopediaScreenJa())),
                      ),
                    );
                  }
                  final t = ts[i - 3];
                  return _JaTile(
                    glyph: t['glyph'] as String,
                    title: t['title_ja'] as String,
                    badge: NewBadge(item: t, ja: true),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CultureTopicScreenJa(topic: t))),
                  ).stagger((i - 1) % 12);
                },
              );
            },
          ),
        ),
      );
}

class _JaTile extends StatelessWidget {
  const _JaTile({required this.glyph, required this.title, this.badge, this.onTap});
  final String glyph, title;
  final Widget? badge;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PressableCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.primary.withValues(alpha: 0.3))),
              child: Text(glyph, style: JaText.style(size: 24, weight: FontWeight.w700, color: CN.primaryText)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Flexible(child: RubyLabel(title, style: JaText.style(size: 15.5, weight: FontWeight.w700).copyWith(height: 1.5))), ?badge]),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: CN.textDim),
          ]),
        ),
      );
}

/// One Persian phrase for Japanese speakers: Persian (RTL) with audio, the hand-written Latin reading, Japanese meaning.
class FaPhraseCard extends StatelessWidget {
  const FaPhraseCard({super.key, required this.p});
  final Map<String, dynamic> p;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(p['fa'] as String, style: TextStyle(fontFamily: CN.faFont, fontSize: 20, fontWeight: FontWeight.w700, color: CN.text)),
              ),
              RomanText(p['latin'] as String, style: TextStyle(fontSize: 13.5, color: CN.accentText, fontWeight: FontWeight.w700)),
              RubyLabel(p['ja'] as String, style: JaText.style(size: 14, color: CN.textDim).copyWith(height: 1.5)),
            ]),
          ),
          SpeakButton(size: 38, tooltip: '再生', request: () => SpeakRequest(p['fa'] as String, lang: 'fa')),
        ]),
      );
}

class CultureTopicScreenJa extends StatelessWidget {
  const CultureTopicScreenJa({super.key, required this.topic});
  final Map<String, dynamic> topic;
  @override
  Widget build(BuildContext context) {
    final t = topic;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: Text(rubyBase(t['title_ja'] as String), style: JaText.style(size: 16, weight: FontWeight.w700)), actions: const [VoiceMenuButton()]),
        body: ListView(padding: cnPagePadding(context, top: 10), children: [
          Row(children: [
            Icon(_icons[t['icon']] ?? Icons.public_rounded, color: CN.primary, size: 30),
            const SizedBox(width: 10),
            Expanded(child: RubyLabel(t['title_ja'] as String, style: JaText.style(size: 18, weight: FontWeight.w800).copyWith(height: 1.5))),
            NewBadge(item: t, ja: true),
          ]),
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: CN.success.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: BorderDirectional(start: BorderSide(color: CN.success, width: 4)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('イランでは', style: JaText.style(size: 15.5, weight: FontWeight.w800, color: CN.success)),
              const SizedBox(height: 6),
              RubyLabel(t['iran_ja'] as String, style: JaText.style(size: 14.5).copyWith(height: 1.5)),
            ]),
          ),
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.accent.withValues(alpha: 0.4))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('日本とのちがい', style: JaText.style(size: 15, weight: FontWeight.w800, color: CN.accentText)),
              const SizedBox(height: 4),
              RubyLabel(t['compare_ja'] as String, style: JaText.style(size: 14.5).copyWith(height: 1.5)),
            ]),
          ),
          for (final tip in (t['tips_ja'] as List).cast<String>()) Padding(padding: const EdgeInsets.only(top: 8), child: _Tip(text: tip, ja: true)),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
            child: Text('使えるペルシア語', style: JaText.style(size: 16, weight: FontWeight.w800, color: CN.accentText)),
          ),
          for (final p in maps(t['ex_fa'])) FaPhraseCard(p: p),
          const RelatedSideLinks(ids: ['proverbs', 'kinaye']),
          SourcesCard(sources: maps(t['sources']), ja: true),
        ]),
      ),
    );
  }
}

// ───────────────────────────── Encyclopedia ─────────────────────────────

/// Evidence badge colour: contradicted = error, unproven/unsourced = warning (accent), partial = dim.
Color evidenceColor(String ev) => switch (ev) {
      'contradicted' => CN.error,
      'partial' => CN.textDim,
      _ => CN.accent,
    };

String _label(Map<String, dynamic> pack, String list, String id, bool ja) {
  for (final m in maps(pack[list])) {
    if (m['id'] == id) return (ja ? m['ja'] : m['fa']) as String;
  }
  return id;
}

/// Entries the side shows: the Persian side all of them; the Japanese side the Iran entries (it learns about Iran).
List<Map<String, dynamic>> encyItems(Map<String, dynamic> pack, {required bool ja}) =>
    [for (final e in maps(pack['items'])) if (!ja || e['origin'] == 'ir') e];

/// Every belief of the side's entries, with its entry (the «باورها / 信じられていること» tab).
List<(Map<String, dynamic>, Map<String, dynamic>)> encyBeliefs(Map<String, dynamic> pack, {required bool ja}) => [
      for (final e in encyItems(pack, ja: ja))
        for (final b in maps(e['beliefs'])) if (!ja || (b['ja'] as String? ?? '').isNotEmpty) (e, b),
    ];

class EncyclopediaScreen extends StatelessWidget {
  const EncyclopediaScreen({super.key});
  @override
  Widget build(BuildContext context) => _Ency(ja: false);
}

class EncyclopediaScreenJa extends StatelessWidget {
  const EncyclopediaScreenJa({super.key});
  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.ltr, child: _Ency(ja: true));
}

class _Ency extends StatelessWidget {
  const _Ency({required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(ja ? 'イラン百科' : 'دانشنامه‌ی ایران و ژاپن', style: ja ? JaText.style(size: 18, weight: FontWeight.w700) : null),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(indicatorColor: CN.primary, tabs: [
              Tab(text: ja ? '事実' : 'واقعیت‌ها'),
              Tab(key: const Key('ency-beliefs-tab'), text: ja ? '信じられていること' : 'باورها'),
            ]),
          ),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('ency'),
            builder: (context, pack) => TabBarView(children: [_EncyList(pack: pack, ja: ja), _BeliefList(pack: pack, ja: ja)]),
          ),
        ),
      );
}

class _EncyList extends StatefulWidget {
  const _EncyList({required this.pack, required this.ja});
  final Map<String, dynamic> pack;
  final bool ja;
  @override
  State<_EncyList> createState() => _EncyListState();
}

class _EncyListState extends State<_EncyList> {
  String _q = '';
  String? _cat;
  String? _origin;
  @override
  Widget build(BuildContext context) {
    final ja = widget.ja;
    final pack = widget.pack;
    final q = _q.toLowerCase();
    final items = encyItems(pack, ja: ja).where((e) {
      if (_cat != null && e['cat'] != _cat) return false;
      if (_origin != null && e['origin'] != _origin) return false;
      if (q.isEmpty) return true;
      final hay = (ja ? '${e['name_ja']} ${e['name_fa']} ${e['r']} ${e['ja']}' : '${e['name_fa']} ${e['name_ja']} ${e['r']} ${e['fa']}').toLowerCase();
      return rubyBase(hay).contains(q);
    }).toList();
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
          child: FilterChip(label: ja ? RubyLabel(label, style: JaText.style(size: 13).copyWith(height: 1.5)) : Text(label), selected: on, onSelected: (_) => tap()),
        );
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ja)
              Text('食べ方・使い方・量はのせていません。薬は説明書か医者にしたがってください。', style: JaText.style(size: 12.5, color: CN.textDim))
            else
              const WarnNote(text: 'اینجا فقط واقعیت، تاریخچه، قانون و خطر است؛ روشِ مصرف و مقدار نیست. دارو فقط طبقِ برچسب یا پزشک.'),
            const SizedBox(height: 8),
            LearnSearch(onChanged: (v) => setState(() => _q = v), hint: ja ? '検索：ドゥーグ、お茶…' : 'جستجو: دوغ، سوشی، قلیان…'),
            Wrap(children: [
              for (final c in maps(pack['cats'])) chip((ja ? c['ja'] : c['fa']) as String, _cat == c['id'], () => setState(() => _cat = _cat == c['id'] ? null : c['id'] as String)),
              if (!ja) ...[
                chip('ایران', _origin == 'ir', () => setState(() => _origin = _origin == 'ir' ? null : 'ir')),
                chip('ژاپن', _origin == 'jp', () => setState(() => _origin = _origin == 'jp' ? null : 'jp')),
              ],
            ]),
          ]);
        }
        final e = items[i - 1];
        final tags = [
          _label(pack, 'cats', e['cat'] as String, ja),
          if (!ja) (e['origin'] == 'ir' ? 'ایران' : 'ژاپن'),
          ja ? (e['era'] == 'old' ? '昔から' : '新しい') : (e['era'] == 'old' ? 'قدیمی' : 'جدید'),
          ja ? (e['freq'] == 'common' ? 'よくある' : 'めずらしい') : (e['freq'] == 'common' ? 'رایج' : 'کمیاب'),
        ];
        final title = (ja ? e['name_ja'] : e['name_fa']) as String;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PressableCard(
            key: Key('ency-${e['id']}'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ja ? Directionality(textDirection: TextDirection.ltr, child: EncyEntryScreen(entry: e, pack: pack, ja: true)) : EncyEntryScreen(entry: e, pack: pack, ja: false))),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: ja ? RubyLabel(title, style: JaText.style(size: 16, weight: FontWeight.w800).copyWith(height: 1.5)) : Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                NewBadge(item: e, ja: ja),
                if ((e['beliefs'] as List? ?? const []).isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.auto_awesome_rounded, size: 16, color: CN.accent)),
              ]),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [for (final t in tags) TagChip(rubyBase(t))]),
            ]),
          ),
        ).stagger((i - 1) % 12);
      },
    );
  }
}

class EncyEntryScreen extends StatelessWidget {
  const EncyEntryScreen({super.key, required this.entry, required this.pack, required this.ja});
  final Map<String, dynamic> entry, pack;
  final bool ja;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    String? f(String k) {
      final v = e[ja ? '${k}_ja' : '${k}_fa'] as String?;
      return (v == null || v.isEmpty) ? null : v;
    }

    final main = (ja ? e['ja'] : e['fa']) as String;
    Widget body(String s) => ja ? RubyLabel(s, style: JaText.style(size: 14.5).copyWith(height: 1.5)) : Text(s, style: TextStyle(fontSize: 14.5, height: 1.75, color: CN.text));
    Widget section(IconData icon, String title, String text, Color c) => Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(16), border: Border.all(color: c.withValues(alpha: 0.35))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Icon(icon, size: 18, color: c), const SizedBox(width: 6), Text(title, style: (ja ? JaText.style(size: 15, weight: FontWeight.w800) : const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)).copyWith(color: c))]),
            const SizedBox(height: 6),
            body(text),
          ]),
        );
    final beliefs = [for (final b in maps(e['beliefs'])) if (!ja || (b['ja'] as String? ?? '').isNotEmpty) b];
    final name = (ja ? e['name_ja'] : e['name_fa']) as String;
    return Scaffold(
      appBar: AppBar(title: Text(rubyBase(name), style: ja ? JaText.style(size: 17, weight: FontWeight.w700) : null), actions: const [VoiceMenuButton()]),
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        Row(children: [
          Expanded(child: ja ? RubyLabel(name, style: JaText.style(size: 21, weight: FontWeight.w800).copyWith(height: 1.5)) : Text(name, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: CN.accentText))),
          if (ja)
            SpeakButton(size: 38, tooltip: '再生', request: () => SpeakRequest((e['name_fa'] as String).split('(').first.trim(), lang: 'fa'))
          else if (e['origin'] == 'jp')
            SpeakButton(size: 38, request: () => SpeakRequest(rubyBase(e['name_ja'] as String))),
        ]),
        Wrap(spacing: 8, children: [
          if (ja) Directionality(textDirection: TextDirection.rtl, child: Text(e['name_fa'] as String, style: TextStyle(fontFamily: CN.faFont, fontSize: 16, color: CN.textDim))),
          if ((e['r'] as String? ?? '').isNotEmpty) RomanText(e['r'] as String, style: TextStyle(fontSize: 13, color: CN.accentText, fontWeight: FontWeight.w700)),
          if (e['latin'] != null) RomanText(e['latin'] as String, style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: CN.textDim)),
        ]),
        const SizedBox(height: 6),
        body(main),
        if (f('hist') != null) section(Icons.history_edu_rounded, ja ? '歴史' : 'تاریخچه', f('hist')!, CN.primary),
        if (f('evidence') != null) section(Icons.science_rounded, ja ? '科学でわかっていること' : 'علم چه می‌گوید', f('evidence')!, CN.textDim),
        if (f('legal') != null) section(Icons.gavel_rounded, ja ? '法律' : 'قانون', f('legal')!, CN.accent),
        if (f('risk') != null) section(Icons.health_and_safety_rounded, ja ? '危険・注意' : 'خطرها', f('risk')!, CN.error),
        if (f('med') != null) section(Icons.medication_rounded, ja ? '薬について' : 'درباره‌ی دارو', f('med')!, CN.error),
        if (f('halal') != null) section(Icons.restaurant_menu_rounded, ja ? '食べられない人へ' : 'حلال/رژیم', f('halal')!, CN.accent),
        if (beliefs.isNotEmpty) ...[
          const SizedBox(height: 14),
          _BeliefsHeader(ja: ja),
          for (final b in beliefs) BeliefCard(belief: b, pack: pack, ja: ja),
        ],
        SourcesCard(sources: maps(e['sources']), ja: ja),
      ]),
    );
  }
}

class _BeliefsHeader extends StatelessWidget {
  const _BeliefsHeader({required this.ja});
  final bool ja;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(Icons.auto_awesome_rounded, color: CN.accent),
          const SizedBox(width: 8),
          Expanded(
            child: ja
                ? RubyLabel('信《しん》じられていること（事実《じじつ》とは別《べつ》です）', style: JaText.style(size: 14, weight: FontWeight.w700).copyWith(height: 1.5))
                : Text('باورها — جدا از واقعیت‌های علمیِ بالا', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: CN.accentText)),
          ),
        ]),
      );
}

class BeliefCard extends StatelessWidget {
  const BeliefCard({super.key, required this.belief, required this.pack, required this.ja, this.entryName});
  final Map<String, dynamic> belief, pack;
  final bool ja;
  final String? entryName;
  @override
  Widget build(BuildContext context) {
    final ev = belief['evidence'] as String;
    final c = evidenceColor(ev);
    final kind = _label(pack, 'belief_kinds', belief['kind'] as String, ja);
    final evl = _label(pack, 'evidence', ev, ja);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CN.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.withValues(alpha: 0.6), width: 1.4, strokeAlign: BorderSide.strokeAlignInside),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (entryName != null) Text(rubyBase(entryName!), style: TextStyle(fontWeight: FontWeight.w900, color: CN.text)),
          TagChip(rubyBase(kind), icon: Icons.label_rounded),
          TagChip(rubyBase(evl), color: c, icon: ev == 'contradicted' ? Icons.cancel_rounded : Icons.help_outline_rounded),
        ]),
        const SizedBox(height: 6),
        ja ? RubyLabel(belief['ja'] as String, style: JaText.style(size: 14).copyWith(height: 1.5)) : Text(belief['fa'] as String, style: TextStyle(fontSize: 14, height: 1.7, fontStyle: FontStyle.italic, color: CN.text)),
      ]),
    );
  }
}

class _BeliefList extends StatelessWidget {
  const _BeliefList({required this.pack, required this.ja});
  final Map<String, dynamic> pack;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final bs = encyBeliefs(pack, ja: ja);
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: bs.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return ja
              ? RubyLabel('ここにあるのは「人々《ひとびと》が信《しん》じていること」です。科学《かがく》で確《たし》かめられたかどうかを、色《いろ》のラベルで示《しめ》しています。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5))
              : const GoldNote(text: 'اینجا «باورهای مردم» است، نه واقعیتِ علمی. برچسبِ رنگی می‌گوید علم درباره‌اش چه می‌داند.', icon: Icons.auto_awesome_rounded);
        }
        final (e, b) = bs[i - 1];
        return BeliefCard(belief: b, pack: pack, ja: ja, entryName: (ja ? e['name_ja'] : e['name_fa']) as String).stagger((i - 1) % 12);
      },
    );
  }
}
