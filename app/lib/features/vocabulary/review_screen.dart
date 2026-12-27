import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/user_store.dart';
import '../academy/pronounce.dart';
import '../../core/mode/app_side.dart';

/// Flash-card review (Leitner boxes), offline. Front: the word. Back: reading, romaji, meanings.
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key, this.collectionId, this.practiceAll = false});
  final int? collectionId;
  final bool practiceAll;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('مرور واژه‌ها', '単語の復習'))),
      body: DictGate(
        builder: (context, db, user) => _Review(db: db, user: user, collectionId: collectionId, practiceAll: practiceAll),
      ),
    );
  }
}

class _Review extends StatefulWidget {
  const _Review({required this.db, required this.user, this.collectionId, required this.practiceAll});
  final DictDb db;
  final UserStore user;
  final int? collectionId;
  final bool practiceAll;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late List<ReviewCard> _cards;
  int _i = 0;
  bool _flipped = false;
  int _knew = 0, _missed = 0;

  @override
  void initState() {
    super.initState();
    _cards = widget.user.dueCards(collectionId: widget.collectionId, limit: 30, includeNotDue: widget.practiceAll);
    if (widget.practiceAll) _cards.shuffle(math.Random());
  }

  void _answer(bool knew) {
    Haptics.light();
    widget.user.answer(_cards[_i].entryId, knew);
    setState(() {
      knew ? _knew++ : _missed++;
      _i++;
      _flipped = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty) {
      return EmptyState(
        icon: Icons.task_alt_rounded,
        title: tr('کارتی برای مرور نیست', '復習するカードはありません'),
        subtitle: tr('واژه‌های تازه ذخیره کنید یا بعداً برگردید.', '新しい単語を保存するか、またあとで来てください。'),
      );
    }
    if (_i >= _cards.length) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.emoji_events_rounded,
              size: 72,
              color: CN.accent,
            ).animate().scale(duration: 600.ms, curve: Curves.elasticOut).then().shimmer(duration: 1200.ms, color: CN.text),
            const SizedBox(height: 14),
            Text(tr('مرور تمام شد!', '復習おわり！'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(tr('بلد بودید: ${faDigits(_knew)} · دوباره: ${faDigits(_missed)}', '覚えていた：${_knew}・もう一度：${_missed}'), style: TextStyle(color: CN.textDim)),
            const SizedBox(height: 18),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('بازگشت', 'もどる'))),
          ],
        ),
      );
    }
    final card = _cards[_i];
    final e = widget.db.entry(card.entryId);
    if (e == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _i++));
      return const SizedBox.shrink();
    }
    final fa = widget.user.persianGloss(e.id);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, cnBottomInset(context, extra: 24)),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _i / _cards.length),
              duration: const Duration(milliseconds: 400),
              builder: (c, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: CN.primary, backgroundColor: CN.surface),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('${faDigits(_i + 1)} / ${faDigits(_cards.length)} · جعبهٔ ${faDigits(card.box)}', '${_i + 1} / ${_cards.length}・箱 ${card.box}'),
            style: TextStyle(fontSize: 12, color: CN.textDim),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _flipped = !_flipped),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_i),
                tween: Tween(begin: 0, end: _flipped ? 1 : 0),
                duration: const Duration(milliseconds: 520),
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
                        width: double.infinity,
                        padding: const EdgeInsets.all(22),
                        decoration: CN.card(glow: back ? CN.accent : CN.primary, radius: 28),
                        child: back ? _backFace(e, fa) : _frontFace(e),
                      ),
                    ),
                  );
                },
              ),
            ),
          ).animate(key: ValueKey('c$_i')).fadeIn(duration: 300.ms).slideX(begin: 0.15, end: 0, curve: Curves.easeOutCubic),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: !_flipped
                ? SizedBox(
                    key: const ValueKey('flip'),
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => setState(() => _flipped = true),
                      icon: const Icon(Icons.flip_rounded),
                      label: Text(tr('نمایش پاسخ', '答えを見る')),
                    ),
                  )
                : Row(
                    key: const ValueKey('answer'),
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: CN.primary,
                            side: BorderSide(color: CN.primary),
                          ),
                          onPressed: () => _answer(false),
                          icon: const Icon(Icons.replay_rounded),
                          label: Text(tr('بلد نبودم', '覚えていなかった')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _answer(true),
                          icon: const Icon(Icons.check_rounded),
                          label: Text(tr('بلد بودم', '覚えていた')),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _frontFace(DictEntry e) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text(
        e.headword,
        textAlign: TextAlign.center,
        style: JaText.style(size: e.headword.length > 4 ? 44 : 64, weight: FontWeight.w700),
      ),
      const SizedBox(height: 18),
      Text(
        tr('معنی و خوانش را به یاد بیاورید، بعد کارت را برگردانید', '意味と読みを思い出してから、カードをめくってください'),
        textAlign: TextAlign.center,
        style: TextStyle(color: CN.textDim, fontSize: 13),
      ),
    ],
  );

  Widget _backFace(DictEntry e, String? fa) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          e.headword,
          textAlign: TextAlign.center,
          style: JaText.style(size: 40, weight: FontWeight.w700),
        ),
        if (e.kanjiForms.isNotEmpty)
          Text(
            e.reading,
            textAlign: TextAlign.center,
            style: JaText.style(size: 20, color: CN.textDim),
          ),
        Center(child: PronounceButton(key: Key('review-play-${e.id}'), text: e.reading, size: 44)),
        if (e.romaji != null)
          Text(
            e.romaji!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 0.6),
          ),
        const SizedBox(height: 14),
        if (fa != null) ...[
          Text(
            fa,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          Text(
            tr('ترجمه هوش مصنوعی از JMdict', 'JMdict からのAI訳'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: CN.accent.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 10),
        ],
        for (final s in e.senses.take(4))
          Directionality(
            textDirection: TextDirection.ltr,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('${s.ord + 1}. ${s.glosses.join('; ')}', style: TextStyle(fontSize: 14, color: CN.text.withValues(alpha: 0.85))),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: [
            for (final m in {for (final s in e.senses) ...s.misc}) MiscChip(m),
          ],
        ),
      ],
    ),
  );
}
