// 1. Split Translation («ترجمه‌ی دوتکه» / 対訳): the text sentence by sentence next to its translation — stacked on a
// phone, two columns on a wide window. Tap (or hover with a mouse) any word: it and its counterpart light up, and
// the strip below shows its reading, romaji (Japanese, computed on the device) or checked Finglish (Persian), and
// its meaning. The alignment comes from the model and was checked on the server against the exact source and
// translation (spans that did not match were dropped); a word with no counterpart is said to have none.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import 'ja_readings.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';
import 'srs.dart';

class SplitAlign {
  SplitAlign(this.index, this.src, this.s, this.tgt, this.t, this.meaning, this.finglish);
  final int index;
  final String src, tgt, meaning;
  final (int, int) s;
  final (int, int)? t;
  final String? finglish;
}

class SplitSentence {
  SplitSentence(this.source, this.translation, this.align);
  final String source, translation;
  final List<SplitAlign> align;

  static List<SplitSentence> parse(Map<String, dynamic> j) => [
        for (final s in jl(j['sentences']))
          () {
            final src = js(s['source']), tr = js(s['translation']);
            final al = <SplitAlign>[];
            for (final a in jl(s['align'])) {
              final sp = jspan(a['s']);
              if (sp == null || sp.$1 < 0 || sp.$2 > src.length || sp.$1 >= sp.$2) continue;
              var tp = jspan(a['t']);
              if (tp != null && (tp.$1 < 0 || tp.$2 > tr.length || tp.$1 >= tp.$2)) tp = null;
              al.add(SplitAlign(al.length, src.substring(sp.$1, sp.$2), sp, tp == null ? '' : tr.substring(tp.$1, tp.$2), tp, js(a['meaning']),
                  a['finglish'] is String && (a['finglish'] as String).isNotEmpty ? a['finglish'] as String : null));
            }
            return SplitSentence(src, tr, al);
          }(),
      ];
}

class SplitTranslationScreen extends StatefulWidget {
  const SplitTranslationScreen({super.key, this.initialText = ''});
  final String initialText;
  @override
  State<SplitTranslationScreen> createState() => _SplitTranslationScreenState();
}

class _SplitTranslationScreenState extends State<SplitTranslationScreen> {
  String? _text;

  @override
  void initState() {
    super.initState();
    if (widget.initialText.trim().isNotEmpty) _text = widget.initialText.trim();
  }

  @override
  Widget build(BuildContext context) {
    final t = _text;
    return Scaffold(
      appBar: AppBar(title: Text(L.t('ترجمه‌ی دوتکه', '対訳ビュー'))),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          LearnInputCard(initial: widget.initialText, maxChars: 2000, minLines: 3, onSubmit: (s) => setState(() => _text = s)),
          const SizedBox(height: 12),
          if (t == null)
            GoldNote(
              text: L.t('جمله‌به‌جمله کنار ترجمه؛ روی هر واژه بزنید تا خودش و معادلش روشن شوند و خوانش و معنایش را ببینید.',
                  '一文ずつ原文と訳を並べて表示。単語をタップすると対応する訳語が光り、読みと意味が出ます。'),
            )
          else
            LearnLoader(
              key: ValueKey('split:$t'),
              feature: 'split',
              text: t,
              lang: detectLang(t) ?? 'ja',
              builder: (context, r) => SplitView(json: r.json, sourceLang: detectLang(t) ?? 'ja'),
            ),
        ],
      ),
    );
  }
}

/// The aligned sentences of one /v1/learn split answer.
class SplitView extends StatelessWidget {
  const SplitView({super.key, required this.json, required this.sourceLang});
  final Map<String, dynamic> json;
  final String sourceLang;

  @override
  Widget build(BuildContext context) {
    final sentences = SplitSentence.parse(json);
    final dropped = (json['dropped_alignments'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (json['coverage_complete'] == false)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: WarnNote(text: L.t('بخشی از متن در پاسخ دقیقاً پیدا نشد و نشان داده نمی‌شود؛ دوباره امتحان کنید.', '原文の一部が応答に正確に見つからず、表示していません。')),
          ),
        for (final (i, s) in sentences.indexed) enter(Padding(padding: const EdgeInsets.only(bottom: 12), child: SentencePair(sentence: s, sourceLang: sourceLang, number: i + 1)), i),
        if (dropped > 0)
          Text(
            L.t('${faDigits(dropped)} پیوند که با متن دقیقاً جور نبود کنار گذاشته شد.', '原文と一致しなかった対応 $dropped 件は除外しました。'),
            style: TextStyle(fontSize: 11, color: CN.textFaint),
          ),
      ],
    );
  }
}

class SentencePair extends StatefulWidget {
  const SentencePair({super.key, required this.sentence, required this.sourceLang, this.number = 1});
  final SplitSentence sentence;
  final String sourceLang;
  final int number;
  @override
  State<SentencePair> createState() => _SentencePairState();
}

class _SentencePairState extends State<SentencePair> {
  int? _sel;
  int? _hover;
  final List<TapGestureRecognizer> _rec = [];
  Future<List<JaWord>>? _jaWords;

  String get _tgtLang => widget.sourceLang == 'ja' ? 'fa' : 'ja';
  String get _jaText => widget.sourceLang == 'ja' ? widget.sentence.source : widget.sentence.translation;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(covariant SentencePair old) {
    super.didUpdateWidget(old);
    if (old.sentence != widget.sentence) {
      _dispose();
      _sel = null;
      _build();
    }
  }

  void _build() {
    for (final a in widget.sentence.align) {
      _rec.add(TapGestureRecognizer()..onTap = () => _pick(a.index));
    }
    _jaWords = jaWords(_jaText);
  }

  void _dispose() {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
  }

  @override
  void dispose() {
    _dispose();
    super.dispose();
  }

  Future<void> _pick(int i) async {
    setState(() => _sel = _sel == i ? null : i);
    if (_sel == null) return;
    final a = widget.sentence.align[i];
    // the word in the language being learned becomes a flashcard (auto-add, optional per word)
    final learnerTarget = LearnPrefs.side.value.target;
    final srcIsTarget = widget.sourceLang == learnerTarget;
    final front = srcIsTarget ? a.src : a.tgt;
    if (front.isEmpty) return;
    String? reading;
    if (learnerTarget == 'ja') {
      final words = await _jaWords!;
      final span = srcIsTarget ? a.s : a.t!;
      reading = spanReading(_jaText, words, span.$1, span.$2)?.kana;
    }
    await srsAutoAdd(
      lang: learnerTarget,
      front: front,
      reading: reading,
      latin: learnerTarget == 'fa' ? a.finglish : null,
      meaning: a.meaning,
      context: srcIsTarget ? widget.sentence.source : widget.sentence.translation,
      source: 'split',
    );
  }

  TextSpan _spans(String text, String lang, List<(int, int, int)> ranges, {required bool tappable}) {
    final base = langStyle(lang, size: lang == 'ja' ? 19 : 17.5);
    final out = <InlineSpan>[];
    var cur = 0;
    for (final (s, e, idx) in ranges) {
      if (s < cur) continue;
      if (s > cur) out.add(TextSpan(text: text.substring(cur, s), style: base));
      final on = _sel == idx || _hover == idx;
      out.add(TextSpan(
        text: text.substring(s, e),
        recognizer: tappable ? _rec[idx] : null,
        onEnter: (_) => setState(() => _hover = idx),
        onExit: (_) => setState(() => _hover = _hover == idx ? null : _hover),
        mouseCursor: SystemMouseCursors.click,
        style: base.copyWith(
          color: on ? CN.onAccent : null,
          backgroundColor: on ? CN.accent : null,
          decoration: TextDecoration.underline,
          decorationStyle: TextDecorationStyle.dotted,
          decorationColor: on ? CN.onAccent : CN.accentText.withValues(alpha: 0.7),
        ),
      ));
      cur = e;
    }
    if (cur < text.length) out.add(TextSpan(text: text.substring(cur), style: base));
    return TextSpan(children: out);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.sentence;
    final srcRanges = [for (final a in s.align) (a.s.$1, a.s.$2, a.index)];
    final tgtRanges = [for (final a in s.align) if (a.t != null) (a.t!.$1, a.t!.$2, a.index)]..sort((x, y) => x.$1.compareTo(y.$1));
    Widget side(String text, String lang, List<(int, int, int)> ranges, {required bool tappable, required String label}) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text(label, style: TextStyle(fontSize: 11, color: CN.textFaint, fontWeight: FontWeight.w700)),
              const Spacer(),
              LangSpeakButton(text, lang, size: 30),
            ]),
            Directionality(
              textDirection: dirOf(lang),
              child: Text.rich(_spans(text, lang, ranges, tappable: tappable), key: Key('split-$lang-${widget.number}')),
            ),
          ],
        );
    final srcSide = side(s.source, widget.sourceLang, srcRanges, tappable: true, label: widget.sourceLang == 'ja' ? L.t('ژاپنی', '日本語') : L.t('فارسی', 'ペルシア語'));
    final tgtSide = side(s.translation, _tgtLang, tgtRanges, tappable: true, label: _tgtLang == 'ja' ? L.t('ژاپنی', '日本語') : L.t('فارسی', 'ペルシア語'));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CN.card(radius: 20, glow: _sel != null ? CN.accent : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 620) {
              return IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: srcSide),
                  VerticalDivider(width: 24, color: CN.line),
                  Expanded(child: tgtSide),
                ]),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [srcSide, Divider(height: 18, color: CN.line), tgtSide]);
          }),
          AnimatedSize(
            duration: CN.medium,
            curve: Curves.easeOutCubic,
            child: _sel == null ? const SizedBox(width: double.infinity) : _detail(s.align[_sel!]),
          ),
        ],
      ),
    );
  }

  Widget _detail(SplitAlign a) {
    final jaIsSource = widget.sourceLang == 'ja';
    final jaSpan = jaIsSource ? a.s : a.t;
    final jaWord = jaIsSource ? a.src : a.tgt;
    final faWord = jaIsSource ? a.tgt : a.src;
    final learnerTarget = LearnPrefs.side.value.target;
    final front = learnerTarget == widget.sourceLang ? a.src : a.tgt;
    return rise(Container(
      key: ValueKey(a.index),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
      decoration: BoxDecoration(
        color: CN.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CN.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (jaWord.isNotEmpty) Text(jaWord, style: langStyle('ja', size: 20, weight: FontWeight.w700)),
                if (jaWord.isNotEmpty && faWord.isNotEmpty) Icon(Icons.sync_alt_rounded, size: 16, color: CN.textDim),
                if (faWord.isNotEmpty) Text(faWord, textDirection: TextDirection.rtl, style: langStyle('fa', size: 18, weight: FontWeight.w700)),
              ]),
            ),
            if (front.isNotEmpty)
              FlashcardToggle(lang: learnerTarget, front: front, latin: learnerTarget == 'fa' ? a.finglish : null, meaning: a.meaning, context: widget.sentence.source, source: 'split'),
          ]),
          const SizedBox(height: 6),
          if (jaSpan != null)
            FutureBuilder<List<JaWord>>(
              future: _jaWords,
              builder: (context, snap) {
                final w = snap.data;
                if (w == null) return const SizedBox(height: 18);
                final r = spanReading(_jaText, w, jaSpan.$1, jaSpan.$2);
                if (r == null) return InfoRow(L.t('خوانش', '読み'), L.t('— (موتور خوانش روی دستگاه، خوانش قطعی برای این تکه ندارد)', '—（端末の読み解析で確定できません）'));
                return Column(children: [
                  InfoRow(L.t('خوانش', '読み'), r.ambiguous ? r.candidates.join(' / ') : (r.kana ?? '—'), lang: 'ja', color: r.ambiguous ? CN.candidate : null),
                  InfoRow(L.t('روماجی', 'ローマ字'), r.romaji, mono: true),
                  if (r.ambiguous) InfoRow('', L.t('چند خوانش ممکن؛ همه نشان داده شده.', '読みが複数あり得ます。すべて表示しています。')),
                  if (r.uncertain) InfoRow('', L.t('خوانش این واژه در فرهنگ روی دستگاه نیست؛ حدس زده نمی‌شود.', '端末の辞書に読みがないため推測しません。')),
                ]);
              },
            )
          else
            InfoRow(L.t('معادل', '対応'), L.t('این واژه در ترجمه معادل جداگانه ندارد.', '訳文に個別の対応語はありません。')),
          if (a.finglish != null) InfoRow(L.t('فینگلیش', 'フィングリッシュ'), a.finglish!, mono: true),
          InfoRow(L.t('معنی', '意味'), a.meaning, lang: LearnPrefs.side.value.l1),
        ],
      ),
    ));
  }
}
