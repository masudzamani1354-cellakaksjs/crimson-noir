// 3. Deep Meaning («معنای عمیق» / 深い意味): for one sentence — why natives phrase it this way, how it feels, what is
// meant but not said, and where a speaker of the learner's language is likely to misunderstand (each trap quotes the
// exact words of the sentence; the server drops any quote that is not in it). Plain everyday words; nothing censored.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';

class DeepMeaningScreen extends StatefulWidget {
  const DeepMeaningScreen({super.key, this.initialText = '', this.contextText});
  final String initialText;
  final String? contextText;
  @override
  State<DeepMeaningScreen> createState() => _DeepMeaningScreenState();
}

class _DeepMeaningScreenState extends State<DeepMeaningScreen> {
  String? _text;
  @override
  void initState() {
    super.initState();
    if (widget.initialText.trim().isNotEmpty) _text = widget.initialText.trim();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(L.t('معنای عمیق', '深い意味'))),
        body: ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            LearnInputCard(initial: widget.initialText, maxChars: 400, onSubmit: (s) => setState(() => _text = s)),
            const SizedBox(height: 12),
            if (_text == null)
              GoldNote(text: L.t('یک جمله بدهید: می‌گوییم چرا اهل زبان این‌طور می‌گویند، چه حسی دارد، چه چیزی ناگفته در آن است و کجا ممکن است اشتباه فهمیده شود.',
                  '一文を入力：なぜネイティブがそう言うのか、どんな感じか、言外の意味、誤解しやすい点を説明します。'))
            else
              DeepMeaningView(sentence: _text!, contextText: widget.contextText),
          ],
        ),
      );
}

class DeepMeaningView extends StatelessWidget {
  const DeepMeaningView({super.key, required this.sentence, this.contextText});
  final String sentence;
  final String? contextText;

  @override
  Widget build(BuildContext context) {
    final lang = detectLang(sentence) ?? 'ja';
    return LearnLoader(
      key: ValueKey('deep:$sentence'),
      feature: 'deep',
      text: sentence,
      lang: lang,
      context: contextText,
      builder: (context, r) {
        final d = (r.json['deep_meaning_fa'] ?? r.json['deep_meaning_ja']) as Map? ?? const {};
        final m = d.cast<String, dynamic>();
        final l1 = r.json.containsKey('deep_meaning_ja') ? 'ja' : 'fa';
        final tr = js(m['translation']);
        var i = 0;
        Widget card(IconData icon, String title, String body, {Color? accent}) => body.trim().isEmpty
            ? const SizedBox.shrink()
            : enter(
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: CN.card(radius: 18, border: (accent ?? CN.primary).withValues(alpha: 0.35)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Icon(icon, size: 18, color: accent ?? CN.primaryText),
                        const SizedBox(width: 8),
                        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 6),
                      Directionality(textDirection: dirOf(l1), child: Text(body, style: langStyle(l1, size: 15))),
                    ]),
                  ),
                ),
                i++);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: CN.card(radius: 18, glow: CN.accent),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Directionality(textDirection: dirOf(lang), child: Text(sentence, style: langStyle(lang, size: 19, weight: FontWeight.w700)))),
                LangSpeakButton(sentence, lang),
              ]),
              if (tr.isNotEmpty) ...[
                const SizedBox(height: 6),
                Directionality(textDirection: dirOf(lang == 'ja' ? 'fa' : 'ja'), child: Text(tr, style: langStyle(lang == 'ja' ? 'fa' : 'ja', size: 15, color: CN.textDim))),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          card(Icons.format_list_numbered_rtl_rounded, L.t('کلمه‌به‌کلمه', '直訳'), js(m['literal'])),
          card(Icons.psychology_alt_rounded, L.t('چرا این‌طور می‌گویند', 'なぜこう言うのか'), js(m['why'])),
          card(Icons.favorite_border_rounded, L.t('حس و حال', 'ニュアンス'), js(m['feel']), accent: CN.accent),
          card(Icons.visibility_off_outlined, L.t('ناگفته‌ها', '言外の意味'), js(m['implicature']), accent: CN.secondary),
          card(Icons.record_voice_over_outlined, L.t('لحن', '文体'), js(m['register'])),
          for (final t in jl(m['misreadings']))
            enter(
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: CN.card(radius: 18, border: CN.warning.withValues(alpha: 0.5)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Icon(Icons.warning_amber_rounded, size: 18, color: CN.warning),
                      const SizedBox(width: 8),
                      Expanded(child: Text(L.t('دام برای فارسی‌زبان', '日本語話者がつまずく点'), style: const TextStyle(fontWeight: FontWeight.w800))),
                      Text(js(t['span']), style: langStyle(lang, size: 16, weight: FontWeight.w700, color: CN.accentText)),
                    ]),
                    const SizedBox(height: 6),
                    InfoRow(L.t('برداشت غلط', '誤解'), js(t['wrong']), lang: l1, color: CN.errorText),
                    InfoRow(L.t('معنی درست', '正しい意味'), js(t['right']), lang: l1, color: CN.success),
                  ]),
                ),
              ),
              i++,
            ),
          for (final c in jss(m['culture'])) card(Icons.public_rounded, L.t('نکته‌ی فرهنگی', '文化メモ'), c),
        ]);
      },
    );
  }
}
