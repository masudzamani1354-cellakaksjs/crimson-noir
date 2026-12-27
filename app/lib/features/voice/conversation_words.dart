// Dictionary inside «مکالمه»: under every conversation bubble the words of the language this side learns are
// tappable (Persian-speaker side: the Japanese words; Japanese-speaker side: the Persian words). A tap opens a small
// card:
//   • Japanese word → reading only when it is confirmed (the JMdict entry's own kana, or the analyzer's dictionary
//     reading when it is not marked uncertain; never guessed), Persian meaning first: the offline gloss bundled with
//     the dictionary (dict_fa), else the AI explanation labelled «ترجمه‌ی ماشینی»; play button; add to the
//     flashcards (SM-2 store of the learning tools).
//   • Persian word (Japanese side) → Japanese equivalents from the dictionary's Persian glosses, else an AI
//     translation labelled «機械翻訳»; play button (Persian voice); add to flashcards.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../audio/widgets/speak.dart';
import '../../core/mode/app_side.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../../romaji/romaji_engine.dart';
import '../dictionary/dict_db.dart';
import '../study/srs.dart';
import '../../core/widgets/ruby_label.dart';

/// One tappable word of a bubble.
class ConvWord {
  const ConvWord(this.surface, {this.lemma, this.reading, this.uncertain = false});
  final String surface;
  final String? lemma;

  /// Analyzer reading (katakana) — used only when [uncertain] is false.
  final String? reading;
  final bool uncertain;
}

/// What the card shows for a word.
class WordInfo {
  const WordInfo({
    required this.word,
    this.headword,
    this.reading,
    this.meaning,
    this.machine = false,
    this.offline = false,
    this.equivalents = const [],
    this.entryId,
  });
  final String word;
  final String? headword;

  /// Confirmed reading (hiragana), null when none is sure.
  final String? reading;
  final String? meaning;

  /// The meaning came from the AI now (labelled «ترجمه‌ی ماشینی» / «機械翻訳»).
  final bool machine;

  /// The meaning is the offline gloss bundled with the dictionary.
  final bool offline;

  /// Japanese-speaker side: Japanese words whose Persian gloss is this word.
  final List<EntrySummary> equivalents;
  final int? entryId;
}

const _skipPos = {'助詞', '助動詞', '記号', '補助記号'};
final _jaChar = RegExp(r'[\u3040-\u30ff\u3400-\u9fff々]');
final _faWord = RegExp(r'[\u0600-\u06ff\u200c]+');

/// Japanese content words of [text] (particles, auxiliaries and punctuation are left out).
Future<List<ConvWord>> japaneseWords(String text) async {
  if (!_jaChar.hasMatch(text)) return const [];
  try {
    final r = await RomajiEngine.instance.convert(text);
    return [
      for (final t in r.tokens)
        if (_jaChar.hasMatch(t.surface) && !_skipPos.contains(t.pos))
          ConvWord(t.surface, lemma: t.lemma, reading: t.reading, uncertain: t.uncertain || t.candidates.length > 1),
    ];
  } catch (_) {
    return const [];
  }
}

/// Persian words of [text] (ZWNJ kept inside a word, trimmed at its ends).
List<ConvWord> persianWords(String text) => [
      for (final m in _faWord.allMatches(text))
        if (m[0]!.replaceAll('\u200c', '').length > 1) ConvWord(m[0]!.replaceAll(RegExp(r'^\u200c+|\u200c+$'), '')),
    ];

/// Offline lookup of a Japanese word: the entry whose written or kana form is the word (dictionary form first).
WordInfo lookupJapanese(DictDb db, ConvWord w) {
  final keys = [if (w.lemma != null && w.lemma!.isNotEmpty && w.lemma != '*') w.lemma!, w.surface];
  DictEntry? e;
  if (db.isReady) {
    for (final k in keys) {
      final hits = db.searchJapanese(k, limit: 20);
      final exact = hits.where((h) => h.kanji == k || h.kana == k).toList();
      if (exact.isNotEmpty) {
        e = db.entry(exact.first.id);
        if (e != null) break;
      }
    }
  }
  if (e == null) {
    final sure = !w.uncertain && w.reading != null && w.reading!.isNotEmpty;
    return WordInfo(word: w.surface, headword: keys.first, reading: sure ? toHiragana(w.reading!) : null);
  }
  final fa = [for (final s in e.senses) if (s.glossFa != null && s.glossFa!.trim().isNotEmpty) s.glossFa!.trim()];
  // reading: the entry's kana form that belongs to the written form found (JMdict data, not a guess)
  final reading = e.kanaForms.isEmpty ? null : e.kanaForms.first.text;
  return WordInfo(
    word: w.surface,
    headword: e.headword,
    reading: reading == e.headword ? null : reading,
    meaning: fa.isEmpty ? null : fa.take(3).join('؛ '),
    offline: fa.isNotEmpty,
    entryId: e.id,
  );
}

/// Offline lookup of a Persian word (Japanese-speaker side): Japanese entries glossed with it.
WordInfo lookupPersian(DictDb db, ConvWord w) {
  final hits = db.isReady ? db.searchPersian(w.surface, limit: 8) : const <EntrySummary>[];
  return WordInfo(word: w.surface, equivalents: hits.take(5).toList(), offline: hits.isNotEmpty);
}

/// The row of tappable words under a bubble.
class ConvWordStrip extends StatefulWidget {
  const ConvWordStrip({super.key, required this.text, required this.lang, this.sentence});

  /// Text of the language this side learns ('ja' on the Persian side, 'fa' on the Japanese side).
  final String text;
  final String lang;
  final String? sentence;

  @override
  State<ConvWordStrip> createState() => _ConvWordStripState();
}

class _ConvWordStripState extends State<ConvWordStrip> {
  List<ConvWord>? _words;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ConvWordStrip old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _load();
  }

  Future<void> _load() async {
    final w = widget.lang == 'ja' ? await japaneseWords(widget.text) : persianWords(widget.text);
    if (mounted) setState(() => _words = w);
  }

  @override
  Widget build(BuildContext context) {
    final ws = _words;
    if (ws == null || ws.isEmpty) return const SizedBox.shrink();
    final ja = widget.lang == 'ja';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Directionality(
        textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (i, w) in ws.indexed)
            ActionChip(
              key: Key('conv-word-$i'),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              label: Text(w.surface, style: ja ? JaText.style(size: 14) : TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 14)),
              onPressed: () => showWordCard(context, w, lang: widget.lang, sentence: widget.sentence ?? widget.text),
            ),
        ]),
      ),
    );
  }
}

/// AI meaning when the offline dictionary has none. Persian side: /v1/dictionary/explain (or translate for a word
/// outside JMdict); Japanese side: translate fa→ja.
typedef AiMeaning = Future<String?> Function(WordInfo info, String lang);

Future<String?> _defaultAi(WordInfo info, String lang) async {
  final api = AppServices.I.api;
  if (lang == 'ja') {
    if (info.entryId != null) {
      final e = DictDb.instance.entry(info.entryId!);
      if (e != null) {
        final j = await api.explainWord(e.headword, reading: e.reading, entry: e.toExplainJson()).timeout(const Duration(seconds: 45));
        final s = (j['summary_fa'] as String?)?.trim();
        if (s != null && s.isNotEmpty) return s;
        final senses = (j['senses'] as List?) ?? const [];
        final m = [for (final x in senses) if (x is Map) ...((x['meanings_fa'] as List?) ?? const []).cast<String>()];
        if (m.isNotEmpty) return m.take(4).join('؛ ');
      }
    }
    final r = await api.translate(TranslateRequest(text: info.headword ?? info.word, direction: TranslateDirection.jaFa)).timeout(const Duration(seconds: 45));
    return r.translationNatural;
  }
  final r = await api.translate(TranslateRequest(text: info.word, direction: TranslateDirection.faJa)).timeout(const Duration(seconds: 45));
  return r.translationNatural;
}

@visibleForTesting
AiMeaning aiMeaning = _defaultAi;

Future<void> showWordCard(BuildContext context, ConvWord w, {required String lang, required String sentence}) {
  final info = lang == 'ja' ? lookupJapanese(DictDb.instance, w) : lookupPersian(DictDb.instance, w);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => WordCard(info: info, lang: lang, sentence: sentence),
  );
}

class WordCard extends StatefulWidget {
  const WordCard({super.key, required this.info, required this.lang, required this.sentence});
  final WordInfo info;
  final String lang;
  final String sentence;
  @override
  State<WordCard> createState() => _WordCardState();
}

class _WordCardState extends State<WordCard> {
  String? _ai;
  bool _aiLoading = false;
  String? _aiError;
  bool _added = false;

  bool get _ja => widget.lang == 'ja';
  WordInfo get i => widget.info;
  bool get _hasOffline => _ja ? i.meaning != null : i.equivalents.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!_hasOffline) unawaited(_askAi());
  }

  Future<void> _askAi() async {
    setState(() {
      _aiLoading = true;
      _aiError = null;
    });
    try {
      final m = await aiMeaning(i, widget.lang);
      if (mounted) setState(() => _ai = (m ?? '').trim().isEmpty ? null : m!.trim());
    } catch (_) {
      if (mounted) setState(() => _aiError = tr('معنی گرفته نشد (اینترنت یا سرور).', '意味《いみ》を取《と》れませんでした（ネットかサーバー）。'));
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  String? get _meaning {
    if (_ja) return i.meaning ?? _ai;
    // ruby markup: the reading is drawn above the kanji (RubyLabel); plainRuby() gives 漢字（かな） for a review card
    if (i.equivalents.isNotEmpty) return i.equivalents.map((e) => e.kanji == null ? e.kana : '${e.kanji}《${e.kana}》').join('、');
    return _ai;
  }

  Future<void> _addCard() async {
    final mm = _meaning;
    if (mm == null) return;
    final m = plainRuby(mm);
    final s = await SrsStore.open();
    if (_ja) {
      s.add(lang: 'ja', front: i.headword ?? i.word, reading: i.reading, meaning: m, context: widget.sentence, source: 'conversation');
    } else {
      s.add(lang: 'fa', front: i.word, meaning: m, context: widget.sentence, source: 'conversation');
    }
    if (mounted) setState(() => _added = true);
  }

  @override
  Widget build(BuildContext context) {
    final m = _meaning;
    final machine = m != null && m == _ai;
    final badge = machine
        ? tr('ترجمه‌ی ماشینی', '機械翻訳')
        : (m != null ? tr('واژه‌نامه‌ی آفلاین', 'オフライン辞書《じしょ》') : null);
    return Padding(
      key: const Key('conv-word-card'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_ja && i.reading != null) Text(i.reading!, key: const Key('conv-word-reading'), style: JaText.style(size: 14, color: CN.accentText)),
              Directionality(
                textDirection: _ja ? TextDirection.ltr : TextDirection.rtl,
                child: Text(_ja ? (i.headword ?? i.word) : i.word,
                    style: _ja ? JaText.style(size: 28, weight: FontWeight.w800) : TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 26, fontWeight: FontWeight.w800)),
              ),
              if (_ja && i.headword != null && i.headword != i.word)
                Text(tr('در جمله: ${i.word}', 'この文では：${i.word}'), style: TextStyle(fontSize: 12, color: CN.textDim)),
            ]),
          ),
          if (_ja)
            SpeakButton(key: const Key('conv-word-play'), size: 42, tooltip: tr('شنیدن', '聞く'), request: () => SpeakRequest(i.headword ?? i.word, key: 'convword:${i.headword ?? i.word}'))
          else
            FaSpeakButton(i.word, key: const Key('conv-word-play'), size: 42, tooltip: tr('شنیدن', '聞く')),
        ]),
        const SizedBox(height: 12),
        if (badge != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: Key(machine ? 'conv-word-machine' : 'conv-word-offline'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: (machine ? CN.warning : CN.success).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
              child: RubyLabel(badge, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: CN.text)),
            ),
          ),
        const SizedBox(height: 6),
        if (m != null)
          Directionality(
            textDirection: textDirOf(m),
            child: RubyLabel(m, key: const Key('conv-word-meaning'), style: _ja ? TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 17, height: 1.8) : JaText.style(size: 17)),
          )
        else if (_aiLoading)
          const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else
          RubyLabel(_aiError ?? tr('معنی پیدا نشد.', '意味《いみ》が見《み》つかりませんでした。'), style: TextStyle(color: CN.textDim)),
        if (_ja && i.reading == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(tr('خوانش مطمئن پیدا نشد؛ حدس زده نمی‌شود.', '確かな読みが見つかりません。推測はしません。'), style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          ),
        const SizedBox(height: 14),
        // Wrap, not Row: the Japanese labels are longer than the Persian ones and must not overflow on a phone.
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          if (_hasOffline && _ai == null && !_aiLoading)
            TextButton.icon(
              key: const Key('conv-word-ai'),
              onPressed: _askAi,
              icon: const Icon(Icons.auto_awesome_rounded, size: 18),
              label: RubyLabel(tr('توضیح هوش مصنوعی', 'AIの説明《せつめい》')),
            ),
          FilledButton.icon(
            key: const Key('conv-word-add'),
            onPressed: m == null || _added ? null : _addCard,
            icon: Icon(_added ? Icons.check_rounded : Icons.style_rounded, size: 18),
            label: RubyLabel(_added ? tr('به کارت‌ها اضافه شد', '追加しました') : tr('افزودن به کارت‌های مرور', '単語《たんご》カードに追加《ついか》')),
          ),
        ]),
        if (_ai != null && _hasOffline) ...[
          const SizedBox(height: 10),
          Text(tr('ترجمه‌ی ماشینی', '機械翻訳'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: CN.warning)),
          Directionality(
            textDirection: textDirOf(_ai!),
            child: Text(_ai!, key: const Key('conv-word-ai-text'), style: TextStyle(fontSize: 14, color: CN.textDim, height: 1.7)),
          ),
        ],
      ]),
    );
  }
}
