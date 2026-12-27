// 4. Smart vocabulary memory — the review session (SM-2) and the card list. Front: the word (Japanese for Persian
// speakers, Persian for Japanese speakers); back: reading / romaji (device) or Finglish, meaning, the sentence it
// came from, and a play button. Four answers (again / hard / good / easy), each showing its next interval.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';
import 'review_reminder.dart';
import 'srs.dart';

class SrsReviewScreen extends StatefulWidget {
  const SrsReviewScreen({super.key, this.lang, this.practiceAll = false});
  final String? lang;
  final bool practiceAll;
  @override
  State<SrsReviewScreen> createState() => _SrsReviewScreenState();
}

class _SrsReviewScreenState extends State<SrsReviewScreen> {
  SrsStore? _s;
  List<SrsCard> _cards = const [];
  int _i = 0;
  bool _flipped = false;


  @override
  void initState() {
    super.initState();
    SrsStore.open().then((s) {
      if (!mounted) return;
      final c = s.due(lang: widget.lang, limit: 40, all: widget.practiceAll);
      if (widget.practiceAll) c.shuffle(math.Random());
      setState(() {
        _s = s;
        _cards = c;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    ReviewReminder.I.scheduleNext();
    super.dispose();
  }

  void _answer(SrsGrade g) {
    final s = _s!;
    Haptics.light();
    final c = _cards[_i];
    final after = s.answer(c.id, g);
    setState(() {

      // a lapse comes back at the end of this session (10-minute relearning step)
      if (g == SrsGrade.again && !widget.practiceAll) _cards = [..._cards, after];
      _i++;
      _flipped = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(L.t('مرور هوشمند', 'スマート復習'))),
      body: s == null
          ? const Center(child: CNLoader())
          : _cards.isEmpty
              ? EmptyState(
                  icon: Icons.task_alt_rounded,
                  title: L.t('کارتی برای مرور نیست', '復習するカードはありません'),
                  subtitle: L.t('واژه‌هایی که در ابزارهای یادگیری لمس می‌کنید خودکار کارت می‌شوند.', '学習ツールでタップした単語は自動でカードになります。'),
                )
              : _i >= _cards.length
                  ? _finished(s)
                  : _card(s, _cards[_i]),
    );
  }

  Widget _finished(SrsStore s) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          pop(Icon(Icons.emoji_events_rounded, size: 72, color: CN.accent)),
          const SizedBox(height: 14),
          Text(L.t('مرور تمام شد!', '復習完了！'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(L.t('امروز: ${faDigits(s.reviewedToday())} مرور · ${faDigits(s.streak())} روز پشت سر هم', '今日 ${s.reviewedToday()} 回 · 連続 ${s.streak()} 日'), style: TextStyle(color: CN.textDim)),
          const SizedBox(height: 18),
          FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(L.t('بازگشت', '戻る'))),
        ]),
      );

  Widget _card(SrsStore s, SrsCard c) {
    final goal = SrsPrefs.dailyGoal.value;
    final today = s.reviewedToday();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, cnBottomInset(context, extra: 24)),
      child: Column(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (today / goal).clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 400),
            builder: (c, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: CN.primary, backgroundColor: CN.surface),
          ),
        ),
        const SizedBox(height: 6),
        Text(L.t('هدف امروز ${faDigits(today)}/${faDigits(goal)} · کارت ${faDigits(_i + 1)} از ${faDigits(_cards.length)}', '今日の目標 $today/$goal · ${_i + 1}/${_cards.length}'),
            style: TextStyle(fontSize: 12, color: CN.textDim)),
        const SizedBox(height: 14),
        Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _flipped = !_flipped),
            child: TweenAnimationBuilder<double>(
              key: ValueKey('${c.id}:$_i'),
              tween: Tween(begin: 0, end: _flipped ? 1 : 0),
              duration: CN.reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 480),
              curve: Curves.easeInOutCubic,
              builder: (context, v, _) {
                final back = v > 0.5;
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateY(math.pi * v),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..rotateY(back ? math.pi : 0),
                    child: Container(
                      key: Key(back ? 'srs-back' : 'srs-front'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(22),
                      decoration: CN.card(glow: back ? CN.accent : CN.primary, radius: 28),
                      child: back ? _back(c) : _front(c),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        AnimatedSwitcher(
          duration: CN.fast,
          child: !_flipped
              ? SizedBox(
                  key: const ValueKey('flip'),
                  width: double.infinity,
                  child: FilledButton.icon(onPressed: () => setState(() => _flipped = true), icon: const Icon(Icons.flip_rounded), label: Text(L.t('نمایش پاسخ', '答えを見る'))),
                )
              : Row(key: const ValueKey('grades'), children: [
                  for (final g in SrsGrade.values) ...[
                    if (g != SrsGrade.again) const SizedBox(width: 6),
                    Expanded(child: _gradeButton(c, g)),
                  ],
                ]),
        ),
      ]),
    );
  }

  Widget _gradeButton(SrsCard c, SrsGrade g) {
    final (label, color) = switch (g) {
      SrsGrade.again => (L.t('دوباره', 'もう一度'), CN.primary),
      SrsGrade.hard => (L.t('سخت', '難しい'), CN.warning),
      SrsGrade.good => (L.t('خوب', '正解'), CN.secondary),
      SrsGrade.easy => (L.t('آسان', '簡単'), CN.success),
    };
    return OutlinedButton(
      key: Key('grade-${g.name}'),
      style: OutlinedButton.styleFrom(foregroundColor: CN.on(CN.surface), side: BorderSide(color: color, width: 1.5), padding: const EdgeInsets.symmetric(vertical: 10)),
      onPressed: () => _answer(g),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
        Text(Sm2.preview(c.state, g, ja: L.ja), style: TextStyle(fontSize: 11, color: CN.textDim)),
      ]),
    );
  }

  Widget _front(SrsCard c) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Directionality(
          textDirection: dirOf(c.lang),
          child: Text(c.front, textAlign: TextAlign.center, style: langStyle(c.lang, size: c.front.length > 5 ? 40 : 56, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 18),
        Text(L.t('خوانش و معنی را به یاد بیاورید، بعد کارت را برگردانید', '読みと意味を思い出してから裏返してください'), textAlign: TextAlign.center, style: TextStyle(color: CN.textDim, fontSize: 13)),
      ]);

  Widget _back(SrsCard c) => SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Directionality(textDirection: dirOf(c.lang), child: Text(c.front, textAlign: TextAlign.center, style: langStyle(c.lang, size: 38, weight: FontWeight.w700))),
          if (c.reading != null && c.reading != c.front) Text(c.reading!, textAlign: TextAlign.center, style: JaText.style(size: 20, color: CN.textDim)),
          Center(child: LangSpeakButton(c.front, c.lang, size: 44)),
          if (c.lang == 'ja') RomajiText(c.reading ?? c.front, size: 18, showLegend: false),
          if (c.lang == 'fa' && c.latin != null)
            Text(c.latin!, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: CN.accentText)),
          const SizedBox(height: 14),
          Directionality(textDirection: dirOf(LearnPrefs.side.value.l1), child: Text(c.meaning, textAlign: TextAlign.center, style: langStyle(LearnPrefs.side.value.l1, size: 18, weight: FontWeight.w700))),
          if (c.context != null && c.context!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Directionality(
              textDirection: dirOf(detectLang(c.context!) ?? c.lang),
              child: Text('«${c.context}»', textAlign: TextAlign.center, style: langStyle(detectLang(c.context!) ?? c.lang, size: 14, color: CN.textDim)),
            ),
          ],
        ]),
      );
}

/// Every flashcard, with its next review; swipe or tap the bin to delete.
class SrsCardsScreen extends StatelessWidget {
  const SrsCardsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(L.t('کارت‌های من', 'マイカード'))),
        body: FutureBuilder<SrsStore>(
          future: SrsStore.open(),
          builder: (context, snap) {
            final s = snap.data;
            if (s == null) return const Center(child: CNLoader());
            return ListenableBuilder(
              listenable: s,
              builder: (context, _) {
                final cards = s.all();
                if (cards.isEmpty) {
                  return EmptyState(icon: Icons.style_outlined, title: L.t('هنوز کارتی نیست', 'カードはまだありません'), subtitle: L.t('در ابزارهای یادگیری روی واژه‌ها بزنید.', '学習ツールで単語をタップしてください。'));
                }
                return ListView.builder(
                  padding: cnPagePadding(context, top: 8),
                  itemCount: cards.length,
                  itemBuilder: (context, i) {
                    final c = cards[i];
                    final due = c.due.difference(DateTime.now());
                    final dueTxt = due.isNegative
                        ? L.t('الان', '今')
                        : due.inDays >= 1
                            ? L.t('${faDigits(due.inDays)} روز دیگر', '${due.inDays}日後')
                            : L.t('${faDigits(due.inHours)} ساعت دیگر', '${due.inHours}時間後');
                    return Dismissible(
                      key: ValueKey(c.id),
                      onDismissed: (_) => s.removeId(c.id),
                      background: Container(color: CN.primary.withValues(alpha: 0.2)),
                      child: ListTile(
                        title: Text(c.front, textDirection: dirOf(c.lang), style: langStyle(c.lang, size: 18, weight: FontWeight.w700)),
                        subtitle: Text('${c.reading ?? c.latin ?? ''}  ${c.meaning}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: CN.textDim)),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          TagChip(dueTxt, color: due.isNegative ? CN.primaryText : CN.textDim),
                          IconButton(tooltip: L.t('حذف', '削除'), icon: Icon(Icons.delete_outline_rounded, color: CN.textDim), onPressed: () => s.removeId(c.id)),
                        ]),
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
      );
}
