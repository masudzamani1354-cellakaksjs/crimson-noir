// Sentence DNA anywhere («دی‌ان‌ای جمله» / 文のDNA): one button ([DnaButton]) that opens the full DNA of a line
// in a sheet over the current page, from the translator, «جمله‌ی خودم», lesson examples / conversation lines /
// exercise feedback, dictionary examples, slang / proverb / kinaye entries, the mini-player and the AI tab.
//
// Public API (other features import only this file):
//   DnaButton(text)                — the icon button (hidden when the text has no Japanese / Persian letters)
//   DnaChip(text)                  — the same action as a labelled chip, for places with room
//   openSentenceDna(context, text) — opens the sheet (several sentences → a picker, one DNA at a time)
//   withDnaAction(child, text)     — adds the button at the end of an existing line (one-line hook, AI tab)
//   dnaSentences(text)             — the sentences the sheet offers (≤300 characters each, like the tool)
//
// What the sheet shows is SentenceDnaView (sentence_dna.dart): every piece with its reading (computed on the device,
// several candidates shown when the dictionary has several, never guessed), its role, the verb built up, register
// and the unsaid, the tree, karaoke while it plays, and flashcards. Speed: the analysis is fetched on tap-down
// (before the finger lifts), cached on the device (SQLite) and in memory for the session, and decoded off the UI
// thread; Japanese readings come from the romaji engine's own isolate.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart' show Haptics;
import '../assistant/assistant_voice_logic.dart' show SpeechUnit;
import '../pronounce/pron_lab.dart' show openPronLab;
import 'ja_readings.dart';
import 'learn_core.dart';
import 'learn_widgets.dart' show dirOf, langStyle;
import 'sentence_dna.dart';
import 'study_routes.dart';

/// Longest sentence the DNA tool takes (same as its own screen).
const kDnaMaxChars = 300;

final _jaLetters = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]');
final _faLetters = RegExp(r'[\u0600-\u06ff]');
final _sentenceEnd = RegExp(r'(?<=[。！？!?؟…])|(?<=[.](?=\s))|\n+');
final _edgeJunk = RegExp(r'^[\s「」『』（）()«»"“”・、،,\-–—]+|[\s「」『』（）()«»"“”、،,\-–—]+$');

/// True when [text] has letters of Japanese or Persian (the two languages DNA explains).
bool dnaCanExplain(String text) => _jaLetters.hasMatch(text) || _faLetters.hasMatch(text);

/// The sentences of [text] the sheet offers, in order, each trimmed and at most [kDnaMaxChars] characters.
/// Pieces without Japanese / Persian letters (numbers, Latin notes) are left out.
List<String> dnaSentences(String text) {
  final out = <String>[];
  for (final raw in text.split(_sentenceEnd)) {
    var s = raw.replaceAll(_edgeJunk, '').trim();
    // a closing bracket / quote that belongs to the sentence stays («…» kept whole when it opens it too)
    if (s.isEmpty || !dnaCanExplain(s)) continue;
    if (s.length > kDnaMaxChars) s = s.substring(0, kDnaMaxChars);
    if (!out.contains(s)) out.add(s);
  }
  return out;
}

/// The context the analysis of [sentence] is asked with: the whole text when it has several sentences (the DNA of a
/// line reads better with its paragraph), else nothing. Prefetch and the sheet use the same key.
String? _dnaContext(String sentence, String whole, String? given) {
  if (given != null && given.trim().isNotEmpty && given.trim() != sentence) return given.length > 1200 ? given.substring(0, 1200) : given;
  final w = whole.trim();
  if (w == sentence || w.length <= sentence.length) return null;
  return w.length > 1200 ? w.substring(0, 1200) : w;
}

/// Starts the analysis of the first sentence of [text] (network + device cache) and its readings, so the sheet is
/// filled by the time it has opened. Safe to call many times (one request per key in flight).
void dnaPrefetch(String text, {String? contextText}) {
  final ss = dnaSentences(text);
  if (ss.isEmpty) return;
  final s = ss.first;
  final lang = detectLang(s) ?? 'ja';
  unawaited(
    LearnService.I
        .fetch('dna', s, lang: lang, learner: LearnPrefs.side.value.l1, context: _dnaContext(s, text, contextText))
        .then((_) {}, onError: (Object _) {}),
  );
  if (lang == 'ja') unawaited(jaWords(s).then((_) {}, onError: (Object _) {}));
}

/// Opens Sentence DNA for [text] in a sheet. [heroTag] (from [DnaButton]) makes the button's icon fly into the
/// sheet's header.
Future<void> openSentenceDna(BuildContext context, String text, {String? contextText, Object? heroTag}) {
  final ss = dnaSentences(text);
  if (ss.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(
    _DnaSheetRoute(
      heroTag: heroTag,
      builder: (_) => DnaSheet(text: text, sentences: ss, contextText: contextText, heroTag: heroTag),
    ),
  );
}

/// True when [text] is mostly in the language this side learns (Japanese on the Persian side, Persian on the
/// Japanese side): the lines of a mixed answer worth a DNA button.
bool dnaIsTargetLine(String text) => text.trim().length >= 2 && detectLang(text) == LearnPrefs.side.value.target;

/// [child] with a DNA button at its end (a line of the AI tab, a lesson line). Unchanged when [text] has nothing
/// DNA can explain or [enabled] is false.
Widget withDnaAction(Widget child, String text, {bool enabled = true, double size = 26}) {
  if (!enabled || !dnaCanExplain(text) || text.trim().length < 2) return child;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Flexible(fit: FlexFit.tight, child: child),
      DnaButton(text, size: size),
    ],
  );
}

// ------------------------------------------------------------------------------------------------- the button

/// The DNA icon button. Hidden when [text] has no Japanese / Persian letters.
class DnaButton extends StatefulWidget {
  const DnaButton(this.text, {super.key, this.size = 34, this.contextText, this.color});
  final String text;
  final double size;
  final String? contextText;
  final Color? color;
  @override
  State<DnaButton> createState() => _DnaButtonState();
}

class _DnaButtonState extends State<DnaButton> {
  final Object _tag = Object();

  @override
  Widget build(BuildContext context) {
    if (!dnaCanExplain(widget.text)) return const SizedBox.shrink();
    final icon = (widget.size * 0.56).clamp(14.0, 30.0);
    return Semantics(
      button: true,
      label: L.t('دی‌ان‌ای جمله', '文のDNA'),
      child: Tooltip(
        message: L.t('دی‌ان‌ای جمله: تکه‌به‌تکه', '文のDNA：部品ごとに'),
        child: InkResponse(
          key: Key('dna-btn-${widget.text.hashCode}'),
          radius: (widget.size < 48 ? 48 : widget.size) * 0.55,
          onTapDown: (_) => dnaPrefetch(widget.text, contextText: widget.contextText),
          onTap: () {
            Haptics.tap();
            unawaited(openSentenceDna(context, widget.text, contextText: widget.contextText, heroTag: _tag));
          },
          // the touch area is at least 48×48 (Android tap-target guideline; screens_sweep2 found 32×32 on the
          // translator result), the disc keeps its own size
          child: SizedBox(
            width: widget.size < 48 ? 48 : widget.size,
            height: widget.size < 48 ? 48 : widget.size,
            child: Center(
              // a soft accent disc so the icon reads as a button next to copy / play icons
              child: Container(
                width: widget.size * 0.82,
                height: widget.size * 0.82,
                decoration: BoxDecoration(shape: BoxShape.circle, color: (widget.color ?? CN.accent).withValues(alpha: 0.12)),
                child: Center(
                  child: Hero(
                    tag: _tag,
                    child: Icon(Icons.account_tree_rounded, size: icon, color: widget.color ?? CN.accentText),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The DNA action as a labelled chip (for places with room, under a sentence).
class DnaChip extends StatefulWidget {
  const DnaChip(this.text, {super.key, this.contextText, this.label});
  final String text;
  final String? contextText;

  /// Chip text (default «دی‌ان‌ای جمله» / 文のDNA).
  final String? label;
  @override
  State<DnaChip> createState() => _DnaChipState();
}

class _DnaChipState extends State<DnaChip> {
  final Object _tag = Object();
  @override
  Widget build(BuildContext context) {
    if (!dnaCanExplain(widget.text)) return const SizedBox.shrink();
    return Listener(
      onPointerDown: (_) => dnaPrefetch(widget.text, contextText: widget.contextText),
      child: ActionChip(
        key: Key('dna-chip-${widget.text.hashCode}'),
        avatar: Hero(
          tag: _tag,
          child: Icon(Icons.account_tree_rounded, size: 18, color: CN.accentText),
        ),
        label: Text(widget.label ?? L.t('دی‌ان‌ای جمله', '文のDNA')),
        onPressed: () {
          Haptics.tap();
          unawaited(openSentenceDna(context, widget.text, contextText: widget.contextText, heroTag: _tag));
        },
      ),
    );
  }
}

// -------------------------------------------------------------------------------------------------- the route

/// Transparent page route (so the Hero flies) with a shared-axis (vertical) entrance: the sheet rises a little,
/// scales from 97 % and fades in over a dimmed page; it leaves faster than it came.
class _DnaSheetRoute extends PageRoute<void> {
  _DnaSheetRoute({required this.builder, this.heroTag});
  final WidgetBuilder builder;
  final Object? heroTag;

  @override
  bool get opaque => false;
  @override
  bool get barrierDismissible => true;
  @override
  Color? get barrierColor => CN.bg.withValues(alpha: 0.72);
  @override
  String? get barrierLabel => L.t('بستن', '閉じる');
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => builder(context);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final c = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: const Interval(0, 0.6, curve: Curves.easeOut),
      ),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(c),
        child: ScaleTransition(scale: Tween(begin: 0.97, end: 1.0).animate(c), alignment: Alignment.bottomCenter, child: child),
      ),
    );
  }
}

// -------------------------------------------------------------------------------------------------- the sheet

/// The DNA sheet: header (icon, title, close), the sentence picker when the text has several sentences, the DNA of
/// the picked one, and the other tools on the same sentence (tone lab, deep meaning, pronunciation lab, full page).
class DnaSheet extends StatefulWidget {
  const DnaSheet({super.key, required this.text, required this.sentences, this.contextText, this.heroTag});
  final String text;
  final List<String> sentences;
  final String? contextText;
  final Object? heroTag;
  @override
  State<DnaSheet> createState() => _DnaSheetState();
}

class _DnaSheetState extends State<DnaSheet> {
  int _pick = 0;
  double _drag = 0;

  String get _sentence => widget.sentences[_pick];

  void _select(int i) {
    if (i == _pick) return;
    Haptics.tap();
    setState(() => _pick = i);
  }

  void _close() => Navigator.of(context).maybePop();

  void _go(String path) {
    final r = GoRouter.maybeOf(context);
    Navigator.of(context).pop();
    r?.push(path);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final wide = mq.size.width >= 840;
    final maxH = mq.size.height * (wide ? 0.9 : 0.92);
    final lang = detectLang(_sentence) ?? 'ja';
    final side = LearnPrefs.side.value;
    final learning = side.target == lang;
    final ctx = _dnaContext(_sentence, widget.text, widget.contextText);
    final sheet = Material(
      key: const Key('dna-sheet'),
      color: CN.bg,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: wide ? BorderRadius.circular(26) : const BorderRadius.vertical(top: Radius.circular(26)),
        side: BorderSide(color: CN.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH, maxWidth: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // drag handle + header: pull down to close
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 400)),
              onVerticalDragEnd: (d) {
                if (_drag > 110 || (d.primaryVelocity ?? 0) > 700) {
                  _close();
                } else {
                  setState(() => _drag = 0);
                }
              },
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: CN.textFaint.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(2)),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 6, 2),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: CN.accent.withValues(alpha: 0.16)),
                          child: Center(
                            child: widget.heroTag == null
                                ? Icon(Icons.account_tree_rounded, size: 20, color: CN.accentText)
                                : Hero(
                                    tag: widget.heroTag!,
                                    child: Icon(Icons.account_tree_rounded, size: 20, color: CN.accentText),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                L.t('دی‌ان‌ای جمله', '文のDNA'),
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: CN.text),
                              ),
                              Text(
                                L.t('تکه‌به‌تکه، خوانش، نقش هر واژه، لحن و درخت جمله', '部品・読み・役割・話し方・文の木'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: CN.textDim),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const Key('dna-sheet-close'),
                          tooltip: L.t('بستن', '閉じる'),
                          onPressed: _close,
                          icon: Icon(Icons.close_rounded, color: CN.textDim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (widget.sentences.length > 1)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  key: const Key('dna-sentence-picker'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  itemCount: widget.sentences.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (c, i) {
                    final s = widget.sentences[i];
                    final l = detectLang(s) ?? 'ja';
                    return ChoiceChip(
                      key: Key('dna-pick-$i'),
                      selected: i == _pick,
                      onSelected: (_) => _select(i),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          s,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: dirOf(l),
                          style: langStyle(l, size: 13.5, weight: FontWeight.w700),
                        ),
                      ),
                    );
                  },
                ),
              ),
            Flexible(
              child: ListView(
                key: const Key('dna-sheet-body'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                shrinkWrap: true,
                children: [
                  // fade-through between sentences; the size follows smoothly
                  AnimatedSize(
                    duration: CN.medium,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: CN.medium,
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topCenter, children: [...prev, ?cur]),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: ScaleTransition(scale: Tween(begin: 0.985, end: 1.0).animate(a), alignment: Alignment.topCenter, child: child),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey('dna-body-$_pick'),
                        child: SentenceDnaView(sentence: _sentence, contextText: ctx),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // the other strong tools on the same sentence, always in reach under the DNA
            Container(
              key: const Key('dna-sheet-tools'),
              decoration: BoxDecoration(
                color: CN.surface,
                border: Border(top: BorderSide(color: CN.line)),
              ),
              padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + mq.padding.bottom),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  ActionChip(
                    key: const Key('dna-to-tone'),
                    avatar: Icon(Icons.tune_rounded, size: 18, color: CN.accentText),
                    label: Text(L.t('آزمایشگاه لحن', 'トーンラボ')),
                    onPressed: () => _go(studyPath('tone', _sentence)),
                  ),
                  ActionChip(
                    key: const Key('dna-to-deep'),
                    avatar: Icon(Icons.psychology_alt_rounded, size: 18, color: CN.accentText),
                    label: Text(L.t('معنای عمیق', '深い意味')),
                    onPressed: () => _go(studyPath('deep', _sentence, context: ctx)),
                  ),
                  if (learning)
                    ActionChip(
                      key: const Key('dna-to-pron'),
                      avatar: Icon(Icons.record_voice_over_rounded, size: 18, color: CN.accentText),
                      label: Text(L.t('بگو و مقایسه کن', 'まねして言う')),
                      onPressed: () {
                        final nav = Navigator.of(context);
                        final s = _sentence;
                        final host = nav.context;
                        nav.pop();
                        openPronLab(host, SpeechUnit(lang: lang, display: s, speak: s, line: 0));
                      },
                    ),
                  ActionChip(
                    key: const Key('dna-to-full'),
                    avatar: Icon(Icons.open_in_full_rounded, size: 18, color: CN.accentText),
                    label: Text(L.t('صفحه‌ی کامل', '全画面')),
                    onPressed: () => _go(studyPath('dna', _sentence, context: ctx)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: wide ? Alignment.center : Alignment.bottomCenter,
        child: AnimatedContainer(
          duration: _drag == 0 ? CN.fast : Duration.zero,
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _drag, 0),
          child: sheet,
        ),
      ),
    );
  }
}
