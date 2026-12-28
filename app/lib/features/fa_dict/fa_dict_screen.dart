// Japanese-speaker side: the Persian dictionary screen (Persian word → Japanese meanings; also a Latin reading or a
// Japanese word to find the Persian). Data and search: fa_dict.dart. Every meaning says where it came from.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../core/off_main.dart' show LatestOnly;
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../dictionary/dictionary_screen.dart';
import 'fa_dict.dart';

TextStyle _fa(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
    TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.4);

const _posJa = {
  'noun': '名詞《めいし》', 'adj': '形容詞《けいようし》', 'verb': '動詞《どうし》', 'adv': '副詞《ふくし》', 'intj': '感動詞《かんどうし》',
  'prep': '前置詞《ぜんちし》', 'pron': '代名詞《だいめいし》', 'num': '数詞《すうし》', 'conj': '接続詞《せつぞくし》', 'phrase': '句《く》',
  'postp': '後置詞《こうちし》', 'particle': '小詞', 'det': '限定詞', 'proverb': 'ことわざ',
};

class FaDictScreen extends StatefulWidget {
  const FaDictScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  State<FaDictScreen> createState() => _FaDictScreenState();
}

class _FaDictScreenState extends State<FaDictScreen> {
  late final _c = TextEditingController(text: widget.initialQuery ?? '');
  final _latest = LatestOnly();
  List<FaDictEntry> _results = const [];
  bool _loading = true;
  Object? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    FaDictWorker.instance.start().then((_) {
      if (!mounted) return;
      setState(() => _loading = false);
      if (_c.text.isNotEmpty) _run(_c.text);
    }, onError: (Object e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e;
        });
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () => _run(q));
  }

  Future<void> _run(String q) async {
    final t = _latest.next();
    final r = await FaDictWorker.instance.search(q);
    if (!mounted || !_latest.isCurrent(t)) return; // an answer for an old keystroke
    setState(() => _results = r);
  }

  @override
  Widget build(BuildContext context) {
    final counts = (FaDictWorker.instance.meta['counts'] as Map?) ?? const {};
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: Text('ペルシア語辞典', style: JaText.style(size: 18, weight: FontWeight.w700))),
        body: ListView(padding: cnPagePadding(context, top: 10), children: [
          TextField(
            key: const Key('fadict-search'),
            controller: _c,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'ペルシア語・ローマ字・日本語で検索',
              hintStyle: JaText.style(size: 14, color: CN.textFaint),
              suffixIcon: _c.text.isEmpty
                  ? null
                  : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() {
                        _c.clear();
                        _results = const [];
                      })),
            ),
          ),
          const SizedBox(height: 8),
          if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CNLoader(size: 22))),
          if (_error != null) WarnNote(text: '辞書を開けませんでした：$_error'),
          if (!_loading && _error == null && _c.text.trim().isEmpty)
            GoldNote(
              key: const Key('fadict-about'),
              text: 'ペルシア語の言葉《ことば》をさがして、日本語の意味《いみ》を見《み》られます（${counts['headwords'] ?? ''}語《ご》）。意味ごとに出典《しゅってん》を出します：'
                  '「Wiktionary」は英語版ウィクショナリーの訳語《やくご》の表《ひょう》で、同じ意味の欄《らん》にあるペルシア語と日本語です。'
                  '「JMdict・機械翻訳《きかいほんやく》」は、このアプリの日本語の辞書《じしょ》の言葉で、そのペルシア語訳がAIの機械翻訳のものです。'
                  '読《よ》み方《かた》は Wiktionary のイランの発音《はつおん》からで、ないときは出しません。',
            ),
          if (!_loading && _c.text.trim().isNotEmpty && _results.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: RubyLabel('見《み》つかりませんでした。', style: JaText.style(size: 14, color: CN.textDim))),
          for (final (i, e) in _results.indexed) _tile(e, i),
        ]),
      ),
    );
  }

  Widget _tile(FaDictEntry e, int i) {
    final first = e.ja.take(3).map((m) => m.ja).join('、');
    return Padding(padding: const EdgeInsets.only(bottom: 8), child: PressableCard(
      key: Key('fadict-hit-$i'),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FaDictEntryScreen(entry: e))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              // a long headword (a whole phrase) shrinks to the row instead of overflowing it
              Flexible(child: Directionality(textDirection: TextDirection.rtl, child: Text(e.fa, maxLines: 2, overflow: TextOverflow.ellipsis, style: _fa(20)))),
              const SizedBox(width: 10),
              if (e.reading.isNotEmpty) Flexible(child: RomanText(e.reading, style: TextStyle(fontSize: 13.5, color: CN.accentText, fontWeight: FontWeight.w700))),
            ]),
            Text(first.isEmpty ? (e.en.isEmpty ? '' : '（英語）${e.en.first}') : first,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: JaText.style(size: 13.5, color: CN.textDim)),
          ]),
        ),
        Icon(Icons.chevron_right_rounded, color: CN.textDim),
      ]),
    ));
  }
}

class FaDictEntryScreen extends StatelessWidget {
  const FaDictEntryScreen({super.key, required this.entry});
  final FaDictEntry entry;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final wt = e.ja.where((m) => m.src == 'wt').toList();
    final jm = e.ja.where((m) => m.src == 'jm').toList();
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: RubyLabel(t, style: JaText.style(size: 14, weight: FontWeight.w800, color: CN.accentText)));
    Widget jaWord(FaDictMeaning m) => InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DictionaryScreen(initialQuery: m.ja))),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text(m.ja, style: JaText.style(size: 18, weight: FontWeight.w700)),
              if (m.kana.isNotEmpty) ...[const SizedBox(width: 8), Text(m.kana, style: JaText.style(size: 13, color: CN.textDim))],
              const Spacer(),
              Icon(Icons.menu_book_rounded, size: 18, color: CN.textFaint),
            ]),
          ),
        );
    // Wiktionary meanings grouped by their English sense box
    final bySense = <String, List<FaDictMeaning>>{};
    for (final m in wt) {
      bySense.putIfAbsent(m.ref as String, () => []).add(m);
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: Text(e.fa, style: _fa(19))),
        body: ListView(padding: cnPagePadding(context, top: 10), children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Directionality(textDirection: TextDirection.rtl, child: Text(e.fa, key: const Key('fadict-head'), style: _fa(38, color: CN.primaryText))),
                if (e.vowelled.isNotEmpty) Directionality(textDirection: TextDirection.rtl, child: Text(e.vowelled, style: _fa(20, weight: FontWeight.w500, color: CN.textDim))),
                if (e.reading.isNotEmpty) RomanText(e.reading, key: const Key('fadict-reading'), style: TextStyle(fontSize: 17, color: CN.accentText, fontWeight: FontWeight.w800)),
              ]),
            ),
            FaSpeakButton(e.vowelled.isNotEmpty ? e.vowelled : e.fa, size: 44),
          ]),
          if (e.pos.isNotEmpty && _posJa[e.pos] != null) Padding(padding: const EdgeInsets.only(top: 6), child: RubyLabel(_posJa[e.pos]!, style: JaText.style(size: 13, color: CN.textDim))),
          if (e.reading.isNotEmpty || e.vowelled.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: RubyLabel('読《よ》み・母音《ぼいん》の記号《きごう》：Wiktionary（イランの発音《はつおん》）', style: JaText.style(size: 11, color: CN.textFaint))),
          if (bySense.isNotEmpty) label('日本語の意味《いみ》（Wiktionary の訳語《やくご》の表《ひょう》）'),
          for (final s in bySense.entries)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: CN.card(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('英語の見出し：${s.key}', style: JaText.style(size: 11.5, color: CN.textFaint)),
                for (final m in s.value) jaWord(m),
              ]),
            ),
          if (jm.isNotEmpty) ...[
            label('JMdict の言葉（ペルシア語訳は機械翻訳《きかいほんやく》）'),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: CN.card(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                RubyLabel('このアプリの日本語の辞書《じしょ》で、ペルシア語訳がこの言葉になっている語《ご》です。訳はAIの機械翻訳なので、まちがっていることがあります。', style: JaText.style(size: 11.5, color: CN.textFaint).copyWith(height: 1.5)),
                for (final m in jm) jaWord(m),
              ]),
            ),
          ],
          if (e.en.isNotEmpty) ...[
            label('英語の意味（Wiktionary）'),
            for (final g in e.en) Text('・$g', style: TextStyle(fontSize: 14, color: CN.text, height: 1.5)),
          ],
          if (e.ja.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: RubyLabel('この言葉の日本語の訳《やく》は、まだ資料《しりょう》にありません。', style: JaText.style(size: 13, color: CN.textDim))),
          const SizedBox(height: 14),
          RubyLabel('出典《しゅってん》：Wiktionary（CC BY-SA 4.0、kaikki.org 経由《けいゆ》）・JMdict（EDRDG、CC BY-SA 4.0）', style: JaText.style(size: 11, color: CN.textFaint)),
        ]),
      ),
    );
  }
}
