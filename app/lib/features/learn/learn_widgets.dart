// Pieces shared by the learning tools: the learner-side switch, the text input card, the load/error/skeleton
// states, the play button for either language, the flashcard bookmark, and the word sheet (reading / romaji /
// Finglish / meaning). Colours are the active theme's CN tokens only; motion is skipped under reduced motion.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../audio/fa/fa_voices.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/api/api_errors.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_core.dart';
import 'srs.dart';

TextDirection dirOf(String lang) => lang == 'fa' ? TextDirection.rtl : TextDirection.ltr;

TextStyle langStyle(String lang, {double size = 17, FontWeight weight = FontWeight.w500, Color? color}) => lang == 'ja'
    ? JaText.style(size: size, weight: weight).copyWith(color: color ?? CN.text, height: 1.7)
    : TextStyle(fontFamily: CN.faFont, fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.9);

/// «فارسی‌زبان ← ژاپنی» / «ژاپنی‌زبان ← فارسی» segmented switch (app-wide).
class LearnerSideSwitch extends StatelessWidget {
  const LearnerSideSwitch({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<LearnerSide>(
        valueListenable: LearnPrefs.side,
        builder: (context, side, _) => SegmentedButton<LearnerSide>(
          key: const Key('learner-side'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: LearnerSide.fa, label: const Text('فارسی‌زبان ← ژاپنی', style: TextStyle(fontSize: 12))),
            ButtonSegment(value: LearnerSide.ja, label: Text('日本語話者 → ペルシア語', style: JaText.style(size: 11.5))),
          ],
          selected: {side},
          onSelectionChanged: (s) => LearnPrefs.setSide(s.first),
        ),
      );
}

/// Multi-line input with a «بررسی» button; detects Japanese vs Persian.
class LearnInputCard extends StatefulWidget {
  const LearnInputCard({super.key, required this.onSubmit, this.initial = '', this.hint, this.maxChars = 400, this.minLines = 2, this.busy = false, this.actionLabel});
  final void Function(String text) onSubmit;
  final String initial;
  final String? hint;
  final int maxChars;
  final int minLines;
  final bool busy;
  final String? actionLabel;
  @override
  State<LearnInputCard> createState() => _LearnInputCardState();
}

class _LearnInputCardState extends State<LearnInputCard> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go() {
    final t = _c.text.trim();
    if (t.isEmpty || widget.busy) return;
    FocusScope.of(context).unfocus();
    widget.onSubmit(t);
  }

  @override
  Widget build(BuildContext context) {
    final lang = detectLang(_c.text);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: CN.card(radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('learn-input'),
            controller: _c,
            minLines: widget.minLines,
            maxLines: 8,
            maxLength: widget.maxChars,
            textDirection: lang == 'ja' ? TextDirection.ltr : (lang == 'fa' ? TextDirection.rtl : null),
            style: langStyle(lang ?? 'fa', size: 17),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: widget.hint ?? L.t('متن ژاپنی یا فارسی را اینجا بنویسید یا بچسبانید', '日本語またはペルシア語の文を入力'),
              border: InputBorder.none,
              counterStyle: TextStyle(color: CN.textFaint, fontSize: 11),
            ),
          ),
          Row(
            children: [
              if (lang != null)
                TagChip(lang == 'ja' ? L.t('ژاپنی', '日本語') : L.t('فارسی', 'ペルシア語'), icon: Icons.translate_rounded, color: CN.accentText),
              const Spacer(),
              if (_c.text.isNotEmpty)
                IconButton(
                  tooltip: L.t('پاک کردن', 'クリア'),
                  onPressed: () => setState(_c.clear),
                  icon: Icon(Icons.close_rounded, color: CN.textDim),
                ),
              FilledButton.icon(
                key: const Key('learn-go'),
                onPressed: lang == null || widget.busy ? null : _go,
                icon: widget.busy ? SizedBox(width: 18, height: 18, child: CNLoader(size: 8, color: CN.onPrimary)) : const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(widget.actionLabel ?? L.t('بررسی', '分析')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Loads one /v1/learn answer and shows skeleton → result (or an honest error with retry).
class LearnLoader extends StatefulWidget {
  const LearnLoader({super.key, required this.feature, required this.text, required this.lang, required this.builder, this.context, this.skeletonLines = 4});
  final String feature, text, lang;
  final String? context;
  final int skeletonLines;
  final Widget Function(BuildContext context, LearnResult r) builder;
  @override
  State<LearnLoader> createState() => _LearnLoaderState();
}

class _LearnLoaderState extends State<LearnLoader> {
  Future<LearnResult>? _f;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LearnLoader old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.feature != widget.feature || old.lang != widget.lang || old.context != widget.context) _load();
  }

  void _load({bool refresh = false}) {
    _f = LearnService.I.fetch(widget.feature, widget.text, lang: widget.lang, learner: LearnPrefs.side.value.l1, context: widget.context, refresh: refresh);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<LearnResult>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) {
            final e = snap.error;
            return ErrorPanel(
              error: e is ApiException ? e : ApiException(ApiErrorKind.unknown, messageRaw: '$e'),
              onRetry: () => setState(() => _load(refresh: true)),
            );
          }
          final r = snap.data;
          if (r == null) {
            return Column(children: [for (var i = 0; i < 2; i++) Padding(padding: const EdgeInsets.only(bottom: 10), child: SkeletonCard(lines: widget.skeletonLines))]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (r.offline)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GoldNote(icon: Icons.cloud_off_rounded, text: L.t('بدون اینترنت: پاسخ ذخیره‌شده‌ی قبلی نشان داده می‌شود.', 'オフライン：保存済みの結果を表示しています。')),
                ),
              widget.builder(context, r),
            ],
          );
        },
      );
}

/// Play button for either language, in the app's free voices: VOICEVOX (Japanese, a REAL style for [emotion] or
/// the normal style) / Piper or Edge (Persian; never Gemini here). One engine per utterance.
class LangSpeakButton extends StatelessWidget {
  const LangSpeakButton(this.text, this.lang, {super.key, this.emotion = 'neutral', this.size = 34});
  final String text, lang, emotion;
  final double size;
  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null || text.trim().isEmpty) return const SizedBox.shrink();
    if (lang == 'fa') {
      return SpeakButton(
        size: size,
        tooltip: L.t('شنیدن', '再生'),
        request: () => SpeakRequest(text, lang: 'fa', key: 'learn:fa:$text', fa: const FaSpec(FaEngine.auto)),
      );
    }
    return SpeakButton(
      size: size,
      tooltip: L.t('شنیدن', '再生'),
      request: () {
        final sel = vs.prefs.selection;
        return SpeakRequest(text, key: 'learn:ja:$emotion:$text', voice: emotion == 'neutral' ? null : VoiceSelection(slot: sel.slot, emotion: emotion, effect: 'none'));
      },
    );
  }
}

/// Bookmark that adds/removes the word as a flashcard.
class FlashcardToggle extends StatefulWidget {
  const FlashcardToggle({super.key, required this.lang, required this.front, this.reading, this.latin, required this.meaning, this.context, required this.source});
  final String lang, front, meaning, source;
  final String? reading, latin, context;
  @override
  State<FlashcardToggle> createState() => _FlashcardToggleState();
}

class _FlashcardToggleState extends State<FlashcardToggle> {
  SrsStore? _s;
  @override
  void initState() {
    super.initState();
    SrsStore.open().then((s) {
      if (!mounted) return;
      setState(() => _s = s);
      s.addListener(_changed);
    }, onError: (_) {});
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) return const SizedBox(width: 40);
    final on = s.has(widget.lang, widget.front);
    return IconButton(
      key: Key('flashcard-${widget.front}'),
      tooltip: on ? L.t('حذف از کارت‌های مرور', '単語カードから外す') : L.t('افزودن به کارت‌های مرور', '単語カードに追加'),
      onPressed: () {
        if (on) {
          s.remove(widget.lang, widget.front);
        } else {
          s.add(lang: widget.lang, front: widget.front, reading: widget.reading, latin: widget.latin, meaning: widget.meaning, context: widget.context, source: widget.source);
        }
      },
      icon: AnimatedSwitcher(
        duration: CN.fast,
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(on ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined, key: ValueKey(on), color: on ? CN.accent : CN.textDim),
      ),
    );
  }
}

/// A label + value row used in word details.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.lang = 'fa', this.mono = false, this.color});
  final String label, value, lang;
  final bool mono;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 12, color: CN.textDim, fontWeight: FontWeight.w600))),
          Expanded(
            child: Directionality(
              textDirection: mono || lang != 'fa' ? TextDirection.ltr : TextDirection.rtl,
              child: Text(
                value,
                textAlign: mono || lang != 'fa' ? TextAlign.left : TextAlign.right,
                style: mono
                    ? TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? CN.text, letterSpacing: 0.4)
                    : langStyle(lang, size: 15, color: color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Section header inside a tool page.
class LearnHeader extends StatelessWidget {
  const LearnHeader({super.key, required this.icon, required this.title, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: CN.primaryText, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: CN.textDim)),
            ]),
          ),
        ]),
      );
}

/// Fade + rise entrance (skipped under reduced motion).
Widget enter(Widget w, int i) => w.stagger(i);

/// A chip that pulses once when it appears (used for highlights).
Widget pop(Widget w) => MotionGate(animate: (c) => c.animate().scaleXY(begin: 0.92, end: 1, duration: 260.ms, curve: Curves.easeOutBack).fadeIn(duration: 200.ms), child: w);

/// Short fade + rise for a panel that just opened (skipped under reduced motion).
Widget rise(Widget w) => MotionGate(
      animate: (c) => c.animate().fadeIn(duration: 220.ms).slideY(begin: 0.08, end: 0, duration: 260.ms, curve: Curves.easeOutCubic),
      child: w,
    );
