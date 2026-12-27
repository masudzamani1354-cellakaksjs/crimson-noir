import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ink_background.dart';
import '../../core/widgets/ja_text.dart';

class _Feature {
  const _Feature(this.title, this.subtitle, this.route, {this.icon, this.glyph, this.push = false, this.hero});
  final String title;
  final String subtitle;
  final String route;
  final IconData? icon;
  final String? glyph;
  final bool push;
  final String? hero;
}

const _features = [
  _Feature('مکالمه', 'حرف زدن با ژاپنی‌ها، تایپ یا صدا', '/conversation', icon: Icons.record_voice_over_rounded, push: true),
  _Feature('کتابچه‌ی سفر', '۲۵۶ جمله‌ی آماده، آفلاین', '/phrasebook', icon: Icons.luggage_rounded, push: true),
  _Feature('دیالوگ و داستان', 'چند شخصیت، تخیلی با افکت', '/dialogues', icon: Icons.theater_comedy_rounded, push: true),
  _Feature('گرامر ژاپنی', 'JLPT N5 تا N1', '/grammar', glyph: '文', push: true),
  _Feature('جمله‌ی خودم', 'دستور زبان، تلفظ و تمرین', '/my-sentence', icon: Icons.school_rounded, push: true),
  _Feature('اصطلاحات', 'عامیانه و فحش، ژاپنی و فارسی', '/slang', glyph: '俗', push: true),
  _Feature('مانگا و داستان', 'دیالوگ، لحن، القاب', '/manga', icon: Icons.auto_stories_rounded, push: true, hero: 'feature-manga'),
  _Feature('واژه‌نامه', 'کانجی، کانا، روماجی', '/dictionary', icon: Icons.menu_book_rounded),
  _Feature('هیراگانا', 'ترتیب خطوط و تمرین', '/academy/hiragana', glyph: 'あ'),
  _Feature('کاتاکانا', 'ترتیب خطوط و تمرین', '/academy/katakana', glyph: 'ア'),
  _Feature('کانجی', 'معنی، خوانش، JLPT', '/academy/kanji', glyph: '漢'),
  _Feature('تمرین نگارش', 'با انگشت بنویسید', '/academy/practice', glyph: '筆'),
  _Feature('واژگان من', 'واژه‌های ذخیره‌شده', '/vocabulary', icon: Icons.bookmarks_rounded, push: true),
  _Feature('علاقه‌مندی‌ها', 'ترجمه‌های نشان‌شده', '/favorites', icon: Icons.favorite_rounded, push: true),
  _Feature('گزارش‌ها', 'وضعیت هوش مصنوعی', '/reports', icon: Icons.monitor_heart_rounded, push: true),
  _Feature('صدا', 'صداها، حالت‌ها، افکت‌ها', '/voice', icon: Icons.graphic_eq_rounded, push: true),
  _Feature('تنظیمات', 'سرور، توکن، حافظه', '/settings', icon: Icons.tune_rounded, push: true),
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
    if (h < 5) return 'شب بخیر';
    if (h < 12) return 'صبح بخیر';
    if (h < 17) return 'روز بخیر';
    if (h < 20) return 'عصر بخیر';
    return 'شب بخیر';
  }

  void _open(_Feature f) {
    if (f.push) {
      context.push(f.route);
    } else {
      context.go(f.route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.I.settings;
    final tip = _tips[DateTime.now().difference(DateTime(2026)).inDays.abs() % _tips.length];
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
                          tooltip: 'تنظیمات',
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
                                  child: Text(
                                    'برای شروع، نشانی سرور و توکن (یا راه‌اندازی یک‌باره) را در تنظیمات وارد کنید.',
                                    style: TextStyle(fontSize: 13.5),
                                  ),
                                ),
                                Icon(Icons.chevron_left_rounded, color: CN.accent),
                              ],
                            ),
                          ).stagger(i++),
                        ),
                      _QuickTranslate(onTap: () => context.go('/translator')).stagger(i++),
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
                              text: '${faDigits(n)} ترجمه در صف است و به‌محض اتصال به سرور خودکار انجام می‌شود.',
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
                    itemCount: _features.length,
                    itemBuilder: (context, k) => _FeatureTile(f: _features[k], tone: k % 3, onTap: () => _open(_features[k])).stagger(k + 2, stepMs: 55),
                  ),
                ),
                SliverPadding(
                  padding: cnPagePadding(context, top: 18),
                  sliver: SliverList.list(
                    children: [
                      GoldNote(title: 'نکته‌ی امروز', text: tip).stagger(14),
                      if (_recent.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const Expanded(
                              child: Text('ترجمه‌های اخیر', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            ),
                            TextButton(onPressed: () => context.go('/history'), child: const Text('همه')),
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
                                  Text(faTime(_recent[k].createdAt), style: TextStyle(fontSize: 11, color: CN.textFaint)),
                                ],
                              ),
                            ),
                          ).stagger(15 + k),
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
          ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(begin: 1, end: 1.07, duration: 1400.ms, curve: Curves.easeInOut),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ترجمه کن', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(
                  draft.trim().isEmpty ? 'ژاپنی ⇄ فارسی، با روماجی و تحلیل جمله' : 'پیش‌نویس: ${draft.replaceAll('\n', ' ')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: CN.textDim),
                ),
              ],
            ),
          ),
          Icon(
            Icons.arrow_back_rounded,
            color: CN.primary,
          ).animate(onPlay: (c) => c.repeat(reverse: true)).moveX(begin: 0, end: -5, duration: 900.ms, curve: Curves.easeInOut),
        ],
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.f, required this.onTap, this.tone = 0});
  final _Feature f;
  final VoidCallback onTap;
  /// 0 primary, 1 secondary, 2 accent: tiles rotate through the theme's three colours (readable *Text variants).
  final int tone;
  @override
  Widget build(BuildContext context) {
    final fg = [CN.primaryText, CN.secondaryText, CN.accentText][tone % 3];
    final tint = [CN.primary, CN.secondary, CN.accent][tone % 3];
    Widget visual = f.glyph != null
        ? Text(
            f.glyph!,
            style: JaText.style(size: 30, weight: FontWeight.w700, color: fg),
          )
        : Icon(f.icon, color: fg, size: 28);
    if (f.hero != null) visual = Hero(tag: f.hero!, child: visual);
    return PressableCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
            child: visual,
          ),
          const Spacer(),
          Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          Text(
            f.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: CN.textFaint),
          ),
        ],
      ),
    );
  }
}
