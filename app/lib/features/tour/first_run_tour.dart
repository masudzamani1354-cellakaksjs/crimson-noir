// First-run tour «راهنمای شروع» / 「はじめてガイド」 (user 2026-12-26: «اول کار به شخص اموزش بده بدون لگ هر کدوم
// از اون ها به چه دردی میخورن»). A few short themed pages, one per part of the app, in the side's own language
// only (Persian side in Persian, RTL; Japanese side in Japanese with furigana, LTR). Shown once after the first-run
// side and theme pickers (and once after the update that brought it); skippable on every page; opened again from
// Settings. Light on purpose: a PageView of plain cards, one isolated looping glyph, no images, no blur.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';

/// Whether the tour still has to be shown, read once before the first frame (main()).
class FirstRunTour {
  FirstRunTour._();
  static const kDone = 'tour.done.v1';
  static bool _pending = false;

  /// Only true after [restore] found no "seen" mark; tests and tools that do not run main() never see the tour.
  static bool get pending => _pending;

  static void restore(SharedPreferences p, {bool skip = false}) => _pending = !skip && !(p.getBool(kDone) ?? false);

  static Future<void> markDone() async {
    _pending = false;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(kDone, true);
    } catch (_) {}
  }

  /// Where the first-run flow goes after the pickers: the tour while it is pending, else Home.
  static String home() => _pending ? '/tour' : '/';
}

class TourStep {
  const TourStep(this.id, this.icon, this.titleFa, this.bodyFa, this.titleJa, this.bodyJa, {this.whereFa, this.whereJa});
  final String id;
  final IconData icon;
  final String titleFa, bodyFa, titleJa, bodyJa;

  /// Where to find it (tab or Home tile), in the side's language.
  final String? whereFa, whereJa;
}

/// The pages, Persian side (learns Japanese) — every line in plain everyday Persian.
const kTourFa = <TourStep>[
  TourStep('welcome', Icons.auto_awesome_rounded, 'به کریمسون نوآر خوش آمدی', 'این برنامه هم مترجم ژاپنی و فارسی است، هم معلم ژاپنی. در چند صفحه‌ی کوتاه می‌بینی هر قسمت به چه دردی می‌خورد.', '', ''),
  TourStep('translator', Icons.translate_rounded, 'مترجم', 'جمله‌ی فارسی یا ژاپنی را بنویس؛ ترجمه‌ی دقیق و بدون سانسور می‌گیری، با خوانش کانجی، صدا و توضیح لحن.', '', '', whereFa: 'نوار پایین: «مترجم»'),
  TourStep('course', Icons.school_rounded, 'آموزش صفر تا صد', 'دوره‌ی کامل ژاپنی از صفر تا پیشرفته. درس‌ها به ترتیب باز می‌شوند: یاد بگیر، تمرین کن، آزمون بده.', '', '', whereFa: 'نوار پایین: «صفر تا صد»'),
  TourStep('academy', Icons.draw_rounded, 'آکادمی', 'هیراگانا، کاتاکانا و کانجی با ترتیب خط و تمرین نوشتن؛ گرامر، حروف اضافه، کِیگو، بازی و مرور روزانه.', '', '', whereFa: 'نوار پایین: «آکادمی»'),
  TourStep('dictionary', Icons.menu_book_rounded, 'واژه‌نامه', 'واژه‌نامه‌ی ژاپنی روی گوشی: معنی، خوانش، مثال و صدا.', '', '', whereFa: 'نوار پایین: «واژه‌نامه»'),
  TourStep('talk', Icons.record_voice_over_rounded, 'مکالمه و هوش مصنوعی', 'در «مکالمه» با تایپ یا صدا حرف زدن را تمرین کن. از «هوش مصنوعی» هر سؤالی درباره‌ی ژاپنی، ژاپن یا خود برنامه بپرس.', '', '', whereFa: 'خانه'),
  TourStep('words', Icons.format_quote_rounded, 'اصطلاحات، ضرب‌المثل، فرهنگ', 'زبان عامیانه، ضرب‌المثل، کنایه و چهارکانجی؛ آشپزی ژاپنی، قوانین ژاپن، پل فرهنگی و دانشنامه.', '', '', whereFa: 'خانه و آکادمی'),
  TourStep('settings', Icons.tune_rounded, 'تنظیمات', 'صدا، تم، اعلان‌ها و «زبان من» در تنظیمات است. این راهنما هم از همان‌جا دوباره باز می‌شود.', '', '', whereFa: 'خانه ← تنظیمات'),
];

/// The pages, Japanese side (learns Persian) — Japanese only, ruby in 《》.
const kTourJa = <TourStep>[
  TourStep('welcome', Icons.auto_awesome_rounded, '', '', 'クリムゾン・ノワールへようこそ', 'ペルシア語《ご》と日本語《にほんご》の翻訳《ほんやく》と、ペルシア語の勉強《べんきょう》のためのアプリです。それぞれの場所《ばしょ》で何《なに》ができるか、短《みじか》く紹介《しょうかい》します。'),
  TourStep('translator', Icons.translate_rounded, '', '', 'ほんやく', '日本語かペルシア語を書《か》くと、正確《せいかく》な訳《やく》が出《で》ます（検閲《けんえつ》なし）。音声《おんせい》と言《い》い方《かた》の説明《せつめい》つき。', whereJa: '下《した》のバー：「ほんやく」'),
  TourStep('course', Icons.school_rounded, '', '', 'ゼロから学《まな》ぶペルシア語', 'ゼロから上級《じょうきゅう》までのコースです。レッスンは順番《じゅんばん》に開《ひら》きます：学ぶ → 練習《れんしゅう》 → テスト。', whereJa: '下のバー：「ゼロから」'),
  TourStep('academy', Icons.draw_rounded, '', '', 'まなぶ', 'ペルシア文字《もじ》の形《かたち》と書《か》き順《じゅん》、文法《ぶんぽう》、前置詞《ぜんちし》、タアーロフ、テスト、ゲーム、毎日《まいにち》の復習《ふくしゅう》。', whereJa: '下のバー：「まなぶ」'),
  TourStep('dictionary', Icons.menu_book_rounded, '', '', 'じしょ', 'ことばの意味《いみ》・読《よ》み方・例文《れいぶん》・音声を調《しら》べられます。', whereJa: '下のバー：「じしょ」'),
  TourStep('talk', Icons.record_voice_over_rounded, '', '', '会話《かいわ》とAI', '「会話」では文字《もじ》でも声《こえ》でも話《はな》す練習ができます。「AIアシスタント」には、ペルシア語やイラン、このアプリのことを何《なん》でも聞《き》けます。', whereJa: 'ホーム'),
  TourStep('words', Icons.format_quote_rounded, '', '', 'スラング・ことわざ・文化《ぶんか》', 'くだけた言葉《ことば》、ことわざ、慣用句《かんようく》。イラン料理《りょうり》、イランの法律《ほうりつ》、文化、百科《ひゃっか》もあります。', whereJa: 'ホームと「まなぶ」'),
  TourStep('settings', Icons.tune_rounded, '', '', '設定《せってい》', '声、テーマ、お知《し》らせ、「わたしの言葉」は設定にあります。このガイドも設定からもう一度《いちど》見《み》られます。', whereJa: 'ホーム → 設定'),
];

class FirstRunTourScreen extends StatefulWidget {
  const FirstRunTourScreen({super.key});
  @override
  State<FirstRunTourScreen> createState() => _FirstRunTourScreenState();
}

class _FirstRunTourScreenState extends State<FirstRunTourScreen> {
  final _pc = PageController();
  int _i = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await FirstRunTour.markDone();
    if (!mounted) return;
    final r = GoRouter.of(context);
    if (r.canPop()) {
      r.pop();
    } else {
      r.go('/');
    }
  }

  void _next(int n) {
    if (_i >= n - 1) {
      _finish();
      return;
    }
    _pc.nextPage(duration: CNMotion.of(context, CNMotion.page), curve: CNMotion.standard);
  }

  @override
  Widget build(BuildContext context) {
    final ja = AppSide.of(context) == AppSide.ja;
    final steps = ja ? kTourJa : kTourFa;
    final last = _i == steps.length - 1;
    final reduce = CN.reduceMotion(context);
    return Directionality(
      textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
      child: Scaffold(
        key: const Key('tour'),
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Row(children: [
                Text(ja ? '${_i + 1} / ${steps.length}' : '${faDigits(_i + 1)} از ${faDigits(steps.length)}', style: TextStyle(fontSize: 13, color: CN.textDim)),
                const Spacer(),
                TextButton(
                  key: const Key('tour-skip'),
                  onPressed: _finish,
                  child: Text(ja ? 'スキップ' : 'رد شدن', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            Expanded(
              child: PageView.builder(
                key: const Key('tour-pages'),
                controller: _pc,
                itemCount: steps.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (context, i) => _StepView(step: steps[i], ja: ja, active: i == _i),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < steps.length; k++)
                  AnimatedContainer(
                    duration: reduce ? Duration.zero : CNMotion.short,
                    curve: CNMotion.standard,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: k == _i ? 22 : 7,
                    height: 7,
                    decoration: BoxDecoration(color: k == _i ? CN.primary : CN.line, borderRadius: BorderRadius.circular(4)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(children: [
                if (_i > 0)
                  TextButton(
                    key: const Key('tour-back'),
                    onPressed: () => _pc.previousPage(duration: CNMotion.of(context, CNMotion.pageReverse), curve: CNMotion.standard),
                    child: Text(ja ? 'もどる' : 'قبلی'),
                  ),
                const Spacer(),
                FilledButton.icon(
                  key: const Key('tour-next'),
                  onPressed: () => _next(steps.length),
                  icon: Icon(last ? Icons.check_rounded : forwardChevron),
                  iconAlignment: IconAlignment.end,
                  label: Text(last ? (ja ? 'はじめる' : 'شروع کنیم') : (ja ? 'つぎへ' : 'بعدی'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ).pressable(),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StepView extends StatelessWidget {
  const _StepView({required this.step, required this.ja, required this.active});
  final TourStep step;
  final bool ja, active;

  @override
  Widget build(BuildContext context) {
    final title = ja ? step.titleJa : step.titleFa;
    final body = ja ? step.bodyJa : step.bodyFa;
    final where = ja ? step.whereJa : step.whereFa;
    final jaStyle = JaText.style;
    Widget text(String s, double size, {FontWeight? weight, Color? color, TextAlign align = TextAlign.center}) => ja
        ? RubyLabel(s, textAlign: align, style: jaStyle(size: size, weight: weight ?? FontWeight.w400, color: color ?? CN.text).copyWith(height: 1.6))
        : Text(s, textAlign: align, style: TextStyle(fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.7));
    // centred on tall phones, scrolls on small ones / large text
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
      key: Key('tour-step-${step.id}'),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 28)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        // the glyph: a fixed glow (rastered once) and a slow breathing loop in its own layer
        Container(
          width: 128,
          height: 128,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.alphaBlend(CN.primary.withValues(alpha: 0.16), CN.surface),
            border: Border.all(color: CN.primary.withValues(alpha: 0.55), width: 2),
            boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.30), blurRadius: 30)],
          ),
          child: Icon(step.icon, size: 60, color: CN.primary).loop(
                (w) => w.animate(onPlay: (c) => loopFew(c, reverse: true)).scaleXY(begin: 0.94, end: 1.06, duration: 1600.ms, curve: Curves.easeInOut),
              ),
        ).stagger(0),
        const SizedBox(height: 28),
        text(title, 23, weight: FontWeight.w800).stagger(1),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: CN.card(),
          child: text(body, 15.5, color: CN.text),
        ).stagger(2),
        if (where != null) ...[
          const SizedBox(height: 14),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.place_outlined, size: 18, color: CN.accent),
            const SizedBox(width: 6),
            Flexible(child: text(where, 13.5, color: CN.accent, weight: FontWeight.w700)),
          ]).stagger(3),
        ],
      ]),
      ),
      ),
    );
  }
}
