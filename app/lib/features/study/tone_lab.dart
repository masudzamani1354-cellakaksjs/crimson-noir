// 5. Tone Lab («آزمایشگاه لحن» / トーンラボ): one sentence in many registers of the language being learned —
// Japanese: 丁寧語 / 尊敬語 / 謙譲語 / タメ口 / friendly / romantic / cold / angry / rude / vulgar / literary;
// Persian: رسمی / محاوره / کتابی / ادبی / لاتی / friendly / romantic / cold / angry / rude / vulgar — each with a plain
// explanation of who says it and what changes. Rude stays rude (nothing masked). Every variant can be played with the
// free voices, one engine per utterance: Japanese in VOICEVOX with the speaker's REAL style for that mood (or its
// normal style when it has none; never a seductive style), Persian with Piper (on device) or Edge (online).
// Readings of the Japanese are computed on the device (romaji line), Persian shows checked Finglish.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';

class ToneLabScreen extends StatefulWidget {
  const ToneLabScreen({super.key, this.initialText = ''});
  final String initialText;
  @override
  State<ToneLabScreen> createState() => _ToneLabScreenState();
}

class _ToneLabScreenState extends State<ToneLabScreen> {
  String? _text;
  @override
  void initState() {
    super.initState();
    if (widget.initialText.trim().isNotEmpty) _text = widget.initialText.trim();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(L.t('آزمایشگاه لحن', 'トーンラボ'))),
        body: ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            LearnInputCard(initial: widget.initialText, maxChars: 300, onSubmit: (s) => setState(() => _text = s)),
            const SizedBox(height: 12),
            if (_text == null)
              GoldNote(text: L.t('یک جمله بدهید (فارسی یا ژاپنی): همان حرف را به ژاپنیِ رسمی، کِیگو (زبان احترام)، خودمانی، عاشقانه، سرد، عصبانی، بی‌ادب و ادبی می‌بینید و می‌شنوید.',
                  '文を入力（日本語またはペルシア語）：同じ内容をフォーマル、口語（محاوره）、書き言葉（کتابی）、文学的（ادبی）、ラーティー（لاتی）、乱暴などのペルシア語で見て、聞けます。'))
            else
              ToneLabView(text: _text!),
          ],
        ),
      );
}

class ToneLabView extends StatelessWidget {
  const ToneLabView({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => LearnLoader(
        key: ValueKey('tone:$text'),
        feature: 'tone',
        text: text,
        lang: detectLang(text) ?? 'ja',
        builder: (context, r) {
          final out = js(r.json['lang']).isEmpty ? LearnPrefs.side.value.target : js(r.json['lang']);
          final base = js(r.json['base']);
          final l1 = js(r.json['learner']).isEmpty ? LearnPrefs.side.value.l1 : js(r.json['learner']);
          final vs = jl(r.json['variants']);
          final missing = jss(r.json['missing']);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (base.isNotEmpty && base != text)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _BaseCard(base: base, lang: out, finglish: r.json['base_finglish'] as String?),
              ),
            for (final (i, v) in vs.indexed) enter(Padding(padding: const EdgeInsets.only(bottom: 10), child: ToneCard(v: v, lang: out, l1: l1)), i),
            if (missing.isNotEmpty)
              Text(L.t('برای ${faDigits(missing.length)} لحن پاسخ معتبری نیامد و نشان داده نمی‌شود.', '${missing.length} 種の文体は有効な結果がなく非表示です。'),
                  style: TextStyle(fontSize: 11, color: CN.textFaint)),
          ]);
        },
      );
}

class _BaseCard extends StatelessWidget {
  const _BaseCard({required this.base, required this.lang, this.finglish});
  final String base, lang;
  final String? finglish;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: CN.card(radius: 16),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(L.t('پایه', 'ベース'), style: TextStyle(fontSize: 11, color: CN.textFaint)),
              Directionality(textDirection: dirOf(lang), child: Text(base, style: langStyle(lang, size: 18, weight: FontWeight.w700))),
              if (lang == 'ja') RomajiText(base, size: 13, showLegend: false) else if (finglish != null) Text(finglish!, textDirection: TextDirection.ltr, style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w700)),
            ]),
          ),
          LangSpeakButton(base, lang),
        ]),
      );
}

const Map<String, IconData> _icons = {
  'teineigo': Icons.handshake_outlined, 'sonkeigo': Icons.workspace_premium_outlined, 'kenjougo': Icons.self_improvement_rounded,
  'casual': Icons.chat_bubble_outline_rounded, 'friendly': Icons.sentiment_satisfied_alt_rounded, 'romantic': Icons.favorite_rounded,
  'cold': Icons.ac_unit_rounded, 'angry': Icons.local_fire_department_rounded, 'rude': Icons.do_not_disturb_on_outlined,
  'vulgar': Icons.report_rounded, 'literary': Icons.auto_stories_rounded, 'rasmi': Icons.handshake_outlined,
  'mohavere': Icons.chat_bubble_outline_rounded, 'ketabi': Icons.menu_book_rounded, 'adabi': Icons.auto_stories_rounded, 'lati': Icons.sports_mma_rounded,
};

class ToneCard extends StatefulWidget {
  const ToneCard({super.key, required this.v, required this.lang, required this.l1});
  final Map<String, dynamic> v;
  final String lang, l1;
  @override
  State<ToneCard> createState() => _ToneCardState();
}

class _ToneCardState extends State<ToneCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final reg = js(v['register']);
    final text = js(v['text']);
    final hot = reg == 'vulgar' || reg == 'rude' || reg == 'angry';
    final color = reg == 'romantic' ? CN.accent : (hot ? CN.primary : CN.secondary);
    final label = L.ja ? js(v['label_ja']) : js(v['label_fa']);
    final freq = switch (js(v['frequency'])) { 'very_common' => L.t('خیلی رایج', 'よく使う'), 'common' => L.t('رایج', '普通'), _ => L.t('کم‌کاربرد', 'まれ') };
    // VOICEVOX style for the mood (the server's mapping; never 'sultry')
    final emotion = js(v['emotion']).isEmpty || js(v['emotion']) == 'sultry' ? 'neutral' : js(v['emotion']);
    return Container(
      key: Key('tone-$reg'),
      decoration: CN.card(radius: 18, border: color.withValues(alpha: 0.45)),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(_icons[reg] ?? Icons.tune_rounded, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: CN.on(CN.surface)))),
                TagChip(freq, color: CN.textDim),
                LangSpeakButton(text, widget.lang, emotion: widget.lang == 'ja' ? emotion : 'neutral', size: 34),
              ]),
              const SizedBox(height: 6),
              Directionality(textDirection: dirOf(widget.lang), child: SelectableText(text, style: langStyle(widget.lang, size: 18, weight: FontWeight.w600))),
              if (widget.lang == 'ja')
                RomajiText(text, size: 13, showLegend: false)
              else if (v['finglish'] is String)
                Text(v['finglish'] as String, textDirection: TextDirection.ltr, style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w700, fontSize: 13)),
              // exact translation of this variant in the user's language, with the same tone (AI, like the whole lab)
              if (js(v['translation']).isNotEmpty)
                Padding(
                  key: Key('tone-tr-$reg'),
                  padding: const EdgeInsets.only(top: 6),
                  child: Directionality(
                    textDirection: dirOf(widget.l1),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: L.t('ترجمه: ', '訳：'), style: TextStyle(fontWeight: FontWeight.w800, color: CN.accentText, fontSize: 13)),
                      TextSpan(text: js(v['translation']), style: langStyle(widget.l1, size: 14.5, color: CN.text)),
                    ])),
                  ),
                ),
              AnimatedSize(
                duration: CN.medium,
                curve: Curves.easeOutCubic,
                child: !_open
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Directionality(
                          textDirection: dirOf(widget.l1),
                          // full text (no «…»); tap the card for who says it to whom
                          child: Text('${js(v['meaning_shift'])}  ${L.t('▾ بیشتر', '▾ くわしく')}', style: langStyle(widget.l1, size: 13, color: CN.textDim)),
                        ),
                      )
                    : rise(Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          InfoRow(L.t('چه کسی، به چه کسی', '誰が誰に'), js(v['explanation']), lang: widget.l1),
                          InfoRow(L.t('چه فرقی دارد', '何が変わる'), js(v['meaning_shift']), lang: widget.l1),
                        ]),
                      )),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
