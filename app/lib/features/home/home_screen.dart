import 'package:flutter/material.dart';
import '../course/course_screens.dart' show CourseHeroCard;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ink_background.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Tips for the Japanese-speaker side (about Persian), in plain Japanese with furigana markup.
const _tipsJa = [
  'ペルシア語《ご》は右《みぎ》から左《ひだり》へ書《か》きます。でも数字《すうじ》は左《ひだり》から右《みぎ》です。',
  'ペルシア語《ご》も日本語《にほんご》と同《おな》じく、動詞《どうし》が文《ぶん》の最後《さいご》に来《き》ます。',
  'ふつうの文《ぶん》では、短《みじか》い母音《ぼいん》（a・e・o）は書《か》きません。読《よ》み方《かた》は言葉《ことば》ごとに覚《おぼ》えます。',
  '「ありがとう」は「メルシー」(مرسی) とも「モタシャッケラム」(متشکرم) とも言《い》います。',
  'ペルシア語《ご》には男性《だんせい》・女性《じょせい》の区別《くべつ》がありません。「او」は「彼《かれ》」にも「彼女《かのじょ》」にもなります。',
];

const _tips = [
  'در روماجی، ذره‌ی は «وا» (wa)، へ «ئه» (e) و を «او» (o) خوانده می‌شود.',
  'کشش مصوت‌ها در روماجی هپبرن با خط روی حرف نشان داده می‌شود: とうきょう → Tōkyō.',
  'っ (تسوی کوچک) حرف بعدی را مشدد می‌کند: きって → kitte.',
  'پسوند «さん» خنثی و محترمانه است؛ «ちゃん» صمیمی و «様» بسیار رسمی.',
  'ん پیش از مصوت یا y با آپاستروف جدا می‌شود: きんえん → kin\'en.',
  'در ترجمه‌های بلند، روی هر جمله بزنید تا تحلیل واژه‌به‌واژه و سبک‌های جایگزین را ببینید.',
  '俺 (ore) «من»ِ مردانه و خودمانی است و 僕 (boku) نرم‌تر و پسرانه‌تر.',
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<HistoryEntry> _recent = const [];

  @override
  void initState() {
    super.initState();
    AppServices.I.db.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AppServices.I.db.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await AppServices.I.db.history(limit: 3);
    if (mounted) setState(() => _recent = r);
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (isJaSide) return h >= 5 && h < 11 ? 'おはようございます' : (h >= 11 && h < 18 ? 'こんにちは' : 'こんばんは');
    if (h < 5) return tr('شب بخیر', 'こんばんは');
    if (h < 12) return tr('صبح بخیر', 'おはようございます');
    if (h < 17) return tr('روز بخیر', 'こんにちは');
    if (h < 20) return tr('عصر بخیر', 'こんにちは');
    return tr('شب بخیر', 'こんばんは');
  }

  void _open(SideFeature f) {
    if (f.push) {
      context.push(f.route);
    } else {
      context.go(f.route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.I.settings;
    final side = AppSide.of(context);
    final features = SideFeatures.forSide(side, SidePlace.home);
    final tips = side == AppSide.ja ? _tipsJa : _tips;
    final tip = (tips[DateTime.now().difference(DateTime(2026)).inDays.abs() % tips.length]);
    var i = 0;
    return Scaffold(
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => InkBackground(
          enabled: s.richMotion,
          child: SafeArea(
            bottom: false,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_greeting, style: TextStyle(color: CN.textDim, fontSize: 14)),
                              const Text(
                                    'Crimson Noir',
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                                  )
                                  .animate()
                                  .fadeIn(duration: 600.ms)
                                  .shimmer(delay: 600.ms, duration: 1600.ms, color: CN.primary.withValues(alpha: 0.7)),
                            ],
                          ),
                        ),
                        const NetIndicator(compact: true),
                        IconButton(
                          tooltip: trp('تنظیمات', '設定《せってい》'),
                          onPressed: () => context.push('/settings'),
                          icon: const Icon(Icons.settings_outlined),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                  sliver: SliverList.list(
                    children: [
                      if (!s.isConfigured)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: PressableCard(
                            border: CN.accent.withValues(alpha: 0.5),
                            glow: CN.accent,
                            onTap: () => context.push('/settings'),
                            child: Row(
                              children: [
                                Icon(Icons.key_rounded, color: CN.accent),
                                SizedBox(width: 10),
                                Expanded(
                                  child: RubyLabel(
                                    tr('برای شروع، نشانی سرور و توکن (یا راه‌اندازی یک‌باره) را در تنظیمات وارد کنید.',
                                        'はじめに「設定《せってい》」でサーバーのアドレスとトークンを入《い》れてください。'),
                                    style: TextStyle(fontSize: 13.5),
                                  ),
                                ),
                                Icon(forwardChevron, color: CN.accent),
                              ],
                            ),
                          ).stagger(i++),
                        ),
                      _QuickTranslate(onTap: () => context.go('/translator')).stagger(i++),
                      const SizedBox(height: 12),
                      // the course, in the middle of Home (user 2026-12-29)
                      const CourseHeroCard().stagger(i++),
                      const SizedBox(height: 12),
                      ListenableBuilder(
                        listenable: AppServices.I.queue,
                        builder: (context, _) {
                          final n = AppServices.I.queue.pendingCount;
                          if (n == 0) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: GoldNote(
                              icon: Icons.schedule_send_rounded,
                              text: tr('${faDigits(n)} ترجمه در صف است و به‌محض اتصال به سرور خودکار انجام می‌شود.',
                                  '翻訳《ほんやく》が$n件《けん》待《ま》っています。サーバーにつながると自動《じどう》で進《すす》みます。'),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid.builder(
                    // fixed tile height that grows with the text size (an aspect ratio overflowed on
                    // narrow phones and with large text)
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 98 + MediaQuery.textScalerOf(context).scale(15) * 1.9 + MediaQuery.textScalerOf(context).scale(11.5) * 1.9,
                    ),
                    itemCount: features.length,
                    itemBuilder: (context, k) {
                      final tile = _FeatureTile(key: Key('home-feature-${features[k].id}'), f: features[k], side: side, tone: k % 3, onTap: () => _open(features[k]));
                      // only the first screenful enters with the stagger: tiles built later by scrolling appear at once
                      // (an index delay + fade on a lazily built tile read as a late pop-in while scrolling)
                      return k < 6 ? tile.stagger(k + 2, stepMs: 55) : tile;
                    },
                  ),
                ),
                SliverPadding(
                  padding: cnPagePadding(context, top: 18),
                  sliver: SliverList.list(
                    children: [
                      GoldNote(title: tr('نکته‌ی امروز', '今日《きょう》のヒント'), text: tip), // below the fold: no entrance delay
                      if (_recent.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: RubyLabel(tr('ترجمه‌های اخیر', '最近《さいきん》の翻訳《ほんやく》'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            ),
                            TextButton(onPressed: () => context.go('/history'), child: Text(tr('همه', 'すべて'))),
                          ],
                        ),
                        for (var k = 0; k < _recent.length; k++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: PressableCard(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              onTap: () => context.go('/history/item/${_recent[k].id}'),
                              child: Row(
                                children: [
                                  Icon(
                                    _recent[k].mode == 'manga' ? Icons.auto_stories_rounded : Icons.translate_rounded,
                                    color: CN.primary,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (_recent[k].japaneseText.isNotEmpty)
                                          JaText(_recent[k].japaneseText.replaceAll('\n', ' '), size: 14, selectable: false, maxLines: 1),
                                        Text(
                                          (_recent[k].direction == 'fa-ja' ? _recent[k].sourceText : _recent[k].translation).replaceAll(
                                            '\n',
                                            ' ',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 13, color: CN.textDim),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(isJaSide ? _jaTime(_recent[k].createdAt) : faTime(_recent[k].createdAt), style: TextStyle(fontSize: 11, color: CN.textFaint)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTranslate extends StatelessWidget {
  const _QuickTranslate({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final draft = AppServices.I.settings.draft('translator');
    return PressableCard(
      onTap: onTap,
      border: CN.primary.withValues(alpha: 0.4),
      glow: CN.primary,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: CN.gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
              boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.5), blurRadius: 18)],
            ),
            child: Hero(
              tag: 'feature-translator',
              child: Icon(Icons.translate_rounded, color: CN.onPrimary, size: 28),
            ),
          ).animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 1, end: 1.07, duration: 1400.ms, curve: Curves.easeInOut).isolated(),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RubyLabel(tr('ترجمه کن', '翻訳《ほんやく》する'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                RubyLabel(
                  draft.trim().isEmpty
                      ? tr('ژاپنی ⇄ فارسی، با روماجی و تحلیل جمله', '日本語《にほんご》 ⇄ ペルシア語《ご》・読《よ》み方《かた》と文《ぶん》の説明《せつめい》つき')
                      : '${tr('پیش‌نویس', '下書き')}: ${draft.replaceAll('\n', ' ')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: CN.textDim),
                ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_forward_rounded, // mirrors itself into ← inside right-to-left text (matchTextDirection)
            color: CN.primary,
          ).animate(onPlay: (c) => loopFew(c, reverse: true)).moveX(begin: 0, end: isJaSide ? 5 : -5, duration: 900.ms, curve: Curves.easeInOut).isolated(),
        ],
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({super.key, required this.f, required this.side, required this.onTap, this.tone = 0});
  final SideFeature f;
  final AppSide side;
  final VoidCallback onTap;
  /// 0 primary, 1 secondary, 2 accent: tiles rotate through the theme's three colours (readable *Text variants).
  final int tone;
  @override
  Widget build(BuildContext context) {
    final fg = [CN.primaryText, CN.secondaryText, CN.accentText][tone % 3];
    final tint = [CN.primary, CN.secondary, CN.accent][tone % 3];
    final glyph = f.glyph(side);
    Widget visual = glyph != null
        ? Text(
            glyph,
            style: JaText.style(size: 30, weight: FontWeight.w700, color: fg),
          )
        : Icon(f.icon, color: fg, size: 28);
    if (f.id == 'manga') visual = Hero(tag: 'feature-manga', child: visual);
    return PressableCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
              child: visual,
            ),
            const Spacer(),
            if (f.isNew) FeatureNewBadge(key: Key('home-new-${f.id}'), ja: side == AppSide.ja),
          ]),
          const Spacer(),
          RubyLabel(f.title(side), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          RubyLabel(
            f.subtitle(side),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: CN.textFaint),
          ),
        ],
      ),
    );
  }
}

String _jaTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'いま';
  if (d.inHours < 1) return '${d.inMinutes}分前';
  if (d.inDays < 1) return '${d.inHours}時間前';
  return '${t.month}/${t.day}';
}
