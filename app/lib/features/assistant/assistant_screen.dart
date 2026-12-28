// «هوش مصنوعی» (Persian side, /ai) / 「AIアシスタント」 (Japanese side, /ja/ai): a chat with an AI helper that only answers
// about this app's subjects (Japanese ⇄ Persian language, translation, grammar, readings, kanji, slang / کنایه /
// proverbs, culture and etiquette, the laws content, study help and quizzes, how to use the app). Not a general chatbot:
// the server answers anything else with a short polite refusal.
//
// Two separate screens (one per side, registered in side_features), the same widgets underneath. Persian text is
// drawn with BidiText, Japanese with RubyLabel (furigana from 漢字《かな》). Every answer carries the label
// «پاسخ هوش مصنوعی — ممکن است اشتباه باشد» / 「AIの回答（まちがいの可能性あり）」; readings come from the model and
// are compared with the app's dictionary (match / differs / not in the dictionary). Tap a Japanese word → dictionary.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../dictionary/dictionary_screen.dart';
import '../voice/conversation_logic.dart' show faClock;
import 'assistant_logic.dart';
import 'assistant_service.dart';

/// Opens the side's AI screen with [context] preloaded («از هوش مصنوعی بپرس» / 「AIに聞く」 buttons).
void openAssistant(BuildContext context, AssistantContext item) {
  final ja = AppSide.of(context) == AppSide.ja;
  context.push(ja ? '/ja/ai' : '/ai', extra: item);
}

/// The «از هوش مصنوعی بپرس» / 「AIに聞く」 button for detail screens (dictionary entry, slang detail, laws detail).
class AskAiButton extends StatelessWidget {
  const AskAiButton({super.key, required this.item});
  final AssistantContext item;
  @override
  Widget build(BuildContext context) {
    final ja = AppSide.of(context) == AppSide.ja;
    return OutlinedButton.icon(
      key: const Key('ask-ai-button'),
      onPressed: () => openAssistant(context, item),
      icon: Icon(Icons.auto_awesome_rounded, size: 18, color: CN.accentText),
      label: ja
          ? RubyLabel('AIに聞《き》く', style: JaText.style(size: 14, weight: FontWeight.w700, color: CN.text))
          : const Text('از هوش مصنوعی بپرس', style: TextStyle(fontWeight: FontWeight.w700)),
    );
  }
}

/// Persian side («هوش مصنوعی»).
class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key, this.initialContext});
  final AssistantContext? initialContext;
  @override
  Widget build(BuildContext context) => AssistantView(side: AppSide.fa, initialContext: initialContext);
}

/// Japanese side (「AIアシスタント」).
class AssistantScreenJa extends StatelessWidget {
  const AssistantScreenJa({super.key, this.initialContext});
  final AssistantContext? initialContext;
  @override
  Widget build(BuildContext context) => AssistantView(side: AppSide.ja, initialContext: initialContext);
}

// --------------------------------------------------------------------------------------------- texts

final _faLetter = RegExp(r'[\u0621-\u063a\u0641-\u064a\u067e\u0686\u0698\u06a9\u06af\u06cc\ufb50-\ufdff\ufe70-\ufeff]');
final _jaLetter = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');

/// A line that is mostly Persian is a right-to-left paragraph even when it starts with a Japanese word («は» …);
/// a Japanese sentence quoting a Persian mark (エザーフェ（ـِ）) stays left to right.
TextDirection _dirOf(String s) {
  final f = _faLetter.allMatches(s).length, j = _jaLetter.allMatches(s).length;
  if (f == 0) return textDirOf(s);
  return f >= j ? TextDirection.rtl : TextDirection.ltr;
}

class _T {
  const _T(this.ja);
  final bool ja;
  String get title => ja ? 'AIアシスタント' : 'هوش مصنوعی';
  String get label => ja ? 'AIの回答《かいとう》（まちがいの可能性《かのうせい》あり）' : 'پاسخ هوش مصنوعی — ممکن است اشتباه باشد';
  String get intro => ja
      ? 'ペルシア語《ご》と日本語《にほんご》、翻訳《ほんやく》、文法《ぶんぽう》、読《よ》み方、スラング・ことわざ、イランと日本の文化《ぶんか》とマナー、アプリの中の法律《ほうりつ》、練習《れんしゅう》やクイズ、アプリの使い方について聞けます。ほかの話題《わだい》には答えません。'
      : 'درباره‌ی زبان ژاپنی و فارسی، ترجمه، گرامر، خوانش و کانجی، اصطلاحات و کنایه و ضرب‌المثل، فرهنگ و آداب ژاپن و ایران، قوانین داخل برنامه، تمرین و آزمونک، و طرز کار با برنامه بپرسید. به موضوع‌های دیگر جواب نمی‌دهد.';
  String get introWarn => ja ? '答《こた》えはAIが書《か》きます。まちがうこともあります。' : 'جواب‌ها را هوش مصنوعی می‌نویسد و ممکن است اشتباه باشد.';
  String get tryThese => ja ? 'たとえば：' : 'مثلاً بپرسید:';
  String get hint => ja ? 'しつもんを書いてください…' : 'سؤالت را بنویس…';
  String get send => ja ? '送る' : 'بفرست';
  String get newChat => ja ? '新しい会話' : 'گفتگوی تازه';
  String get thinking => ja ? '考《かんが》えています…' : 'دارد می‌نویسد…';
  String get copy => ja ? '回答' : 'پاسخ';
  String get offline => ja
      ? 'インターネットにつながっていません。AIはオンラインのときだけ使えます（辞書《じしょ》やレッスンはオフラインでも使えます）。'
      : 'اینترنت وصل نیست. هوش مصنوعی فقط با اینترنت کار می‌کند؛ واژه‌نامه و درس‌ها آفلاین هم هستند.';
  String quota(DateTime? reset) => ja
      ? '今日のAI利用上限に達しました。${reset == null ? 'あしたまた使えます。' : '${jaClock(reset.toLocal())}ごろ（この端末《たんまつ》の時刻《じこく》）にまた使えます。'}'
      : 'سهمیه‌ی امروز هوش مصنوعی تمام شد. ${reset == null ? 'فردا دوباره می‌شود پرسید.' : '${faClock(reset)} (به وقت گوشی شما) دوباره باز می‌شود.'}';
  String get busy => ja ? 'いま利用《りよう》が多《おお》すぎます。1分ほど待《ま》ってからもう一度《いちど》送ってください。' : 'الان درخواست‌ها زیاد است؛ یک دقیقه صبر کنید و دوباره بفرستید.';
  String get failed => ja ? '答《こた》えを作れませんでした。もう一度《いちど》送ってください。' : 'جواب آماده نشد. دوباره بفرستید.';
  String get unreachable => ja
      ? 'サーバーにつながりません。VPNや設定《せってい》のサーバーを確認《かくにん》してください。'
      : 'به سرور وصل نمی‌شویم. فیلترشکن یا نشانی سرور در تنظیمات را بررسی کنید.';
  String get retry => ja ? 'もう一度' : 'دوباره';
  String about(String t) => ja ? 'この項目《こうもく》について：$t' : 'درباره‌ی: $t';
  String get defaultQuestion => ja ? 'これをやさしく説明して。' : 'این را ساده توضیح بده.';
  String get words => ja ? 'ことば（タップで辞書《じしょ》）' : 'واژه‌ها (بزنید تا واژه‌نامه باز شود)';
  String get readingsAi => ja ? '読《よ》み方はAIが書いたものです。' : 'خوانش‌ها را هوش مصنوعی نوشته است.';
  String readingsChecked(int ok, int n) => ja ? '$n個のうち$ok個が辞書《じしょ》と同じ。' : '${faDigitsAlways(ok)} از ${faDigitsAlways(n)} با واژه‌نامه یکی است.';
  String differs(String w, String ai, List<String> d) => ja
      ? '「$w」：AIは「$ai」、辞書《じしょ》は「${d.join('・')}」'
      : '«$w»: هوش مصنوعی «$ai» نوشته، واژه‌نامه «${d.join('・')}»';
  String get differsTitle => ja ? '辞書《じしょ》とちがう読《よ》み方' : 'خوانش متفاوت با واژه‌نامه';
  String get pickWord => ja ? 'どのことばを辞書《じしょ》で見ますか？' : 'کدام واژه را در واژه‌نامه ببینیم؟';
  String get offTopic => ja ? 'アプリの話題《わだい》ではありません' : 'خارج از موضوع برنامه';
  List<String> get starters => ja
      ? const [
          'ペルシア語《ご》のことわざ「آب که از سر گذشت چه یک نی چه صد نی」をやさしく説明《せつめい》して',
          'わたしのペルシア語《ご》をなおして：من دیروز به مدرسه میرم',
          'エザーフェ（ـِ）ってなに？かんたんな例《れい》で',
          'ペルシア語《ご》の小さいクイズを出して',
          'タアーロフ（تعارف）ってどういうこと？',
          'アプリで単語《たんご》を保存《ほぞん》するには？',
        ]
      : const [
          'ضرب‌المثل «آب که از سر گذشت چه یک نی چه صد نی» را ساده توضیح بده و مثل ژاپنی‌اش را بگو',
          'جمله‌ی ژاپنی‌ام را درست کن: 昨日学校に行きます',
          'فرق «は» و «が» چیست؟ با مثال ساده',
          'یک آزمونک کوچک هیراگانا از من بگیر',
          'در ژاپن موقع هدیه دادن چه کار کنم؟',
          'چطور در برنامه واژه‌ها را ذخیره کنم؟',
        ];
}

// --------------------------------------------------------------------------------------------- view

class AssistantView extends StatefulWidget {
  const AssistantView({super.key, required this.side, this.initialContext, this.service});
  final AppSide side;
  final AssistantContext? initialContext;
  final AssistantService? service;
  @override
  State<AssistantView> createState() => _AssistantViewState();
}

class _AssistantViewState extends State<AssistantView> {
  late final AssistantService _svc = widget.service ?? AssistantService.I;
  late final _T t = _T(widget.side == AppSide.ja);
  final _input = TextEditingController();
  final _scroll = ScrollController();
  AssistantContext? _ctx;
  bool _busy = false;
  String? _error; // ruby markup allowed
  bool _errorOffline = false;
  String? _lastFailed;

  bool get _ja => widget.side == AppSide.ja;
  AiSession get _s => _svc.session(widget.side);

  @override
  void initState() {
    super.initState();
    _ctx = widget.initialContext;
    if (_ctx != null) _input.text = t.defaultQuestion;
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: CN.fast, curve: Curves.easeOut);
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    if (text.length > AiSessionLimits.maxMessageChars) {
      showCnSnack(context, _ja ? '長すぎます（${AiSessionLimits.maxMessageChars}文字まで）' : 'خیلی طولانی است (حداکثر ${faDigitsAlways(AiSessionLimits.maxMessageChars)} نویسه)', icon: Icons.info_outline);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _errorOffline = false;
      _lastFailed = text;
    });
    _toEnd();
    try {
      await _svc.ask(widget.side, text, context: _ctx);
      if (!mounted) return;
      _input.clear();
      setState(() {
        _ctx = null; // the item goes with the first question only
        _lastFailed = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorOffline = e.kind == ApiErrorKind.offline;
        _error = switch (e.kind) {
          ApiErrorKind.offline => t.offline,
          ApiErrorKind.serverUnreachable => t.unreachable,
          ApiErrorKind.quotaExhausted => e.resetAt != null ? t.quota(e.resetAt) : t.busy,
          _ => t.failed,
        };
        if (preset != null) _input.text = text;
      });
    } catch (_) {
      if (mounted) setState(() => _error = t.failed);
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  void _newChat() {
    setState(() {
      _s.clear();
      _error = null;
      _ctx = null;
      _input.clear();
    });
  }

  TextStyle get _jaStyle => JaText.style(size: 16, weight: FontWeight.w500, color: CN.text).copyWith(height: 1.5);
  TextStyle get _faStyle => TextStyle(fontSize: 15, height: 1.65, color: CN.text);

  @override
  Widget build(BuildContext context) {
    final online = _svc.online;
    final msgs = _s.messages;
    return Scaffold(
      key: Key(_ja ? 'assistant-ja' : 'assistant-fa'),
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_awesome_rounded, size: 20, color: CN.accentText),
          const SizedBox(width: 8),
          Flexible(child: Text(t.title, style: _ja ? JaText.style(size: 19, weight: FontWeight.w800, color: CN.text) : null)),
        ]),
        actions: [
          if (msgs.isNotEmpty)
            IconButton(key: const Key('assistant-new'), tooltip: t.newChat, icon: const Icon(Icons.add_comment_outlined), onPressed: _busy ? null : _newChat),
          const NetIndicator(compact: true),
        ],
      ),
      body: Column(children: [
        if (!online) _banner(t.offline, Icons.cloud_off_rounded, key: const Key('assistant-offline')),
        Expanded(
          child: msgs.isEmpty && !_busy
              ? _intro()
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  children: [
                    for (final m in msgs) m.isUser ? _userBubble(m) : _aiBubble(m),
                    if (_busy) _thinking(),
                  ],
                ),
        ),
        if (_error != null) _errorBox(),
        if (_ctx != null) _contextChip(),
        _inputBar(online),
      ]),
    );
  }

  Widget _banner(String text, IconData icon, {Key? key}) => Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        color: CN.surfaceHigh,
        child: Row(children: [
          Icon(icon, size: 18, color: CN.textDim),
          const SizedBox(width: 8),
          Expanded(child: _ja ? RubyLabel(text, style: JaText.style(size: 12.5, color: CN.textDim)) : BidiText(text, style: TextStyle(fontSize: 12.5, color: CN.textDim))),
        ]),
      );

  Widget _intro() {
    return ListView(
      key: const Key('assistant-intro'),
      padding: cnPagePadding(context, top: 12),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.auto_awesome_rounded, color: CN.accentText),
              const SizedBox(width: 8),
              Expanded(child: _ja ? RubyLabel(t.title, style: JaText.style(size: 17, weight: FontWeight.w800, color: CN.text)) : Text(t.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 8),
            _ja ? RubyLabel(t.intro, style: JaText.style(size: 14, color: CN.text).copyWith(height: 1.5)) : BidiText(t.intro, style: TextStyle(fontSize: 14, height: 1.6, color: CN.text)),
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.info_outline_rounded, size: 15, color: CN.warning),
              const SizedBox(width: 6),
              Expanded(child: _ja ? RubyLabel(t.introWarn, style: JaText.style(size: 12.5, weight: FontWeight.w700, color: CN.warning)) : BidiText(t.introWarn, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: CN.warning))),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        _ja ? RubyLabel(t.tryThese, style: JaText.style(size: 13, weight: FontWeight.w700, color: CN.textDim)) : Text(t.tryThese, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: CN.textDim)),
        const SizedBox(height: 6),
        for (final (i, q) in t.starters.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PressableCard(
              key: Key('assistant-starter-$i'),
              onTap: () => _send(rubyBase(q)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Icon(Icons.chat_bubble_outline_rounded, size: 17, color: CN.accentText),
                const SizedBox(width: 10),
                Expanded(child: _ja ? RubyLabel(q, style: JaText.style(size: 14, color: CN.text)) : BidiText(q, direction: TextDirection.rtl, style: TextStyle(fontSize: 14, color: CN.text, height: 1.5))),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _userBubble(AiMessage m) {
    final w = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        constraints: BoxConstraints(maxWidth: w * 0.82),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.primary.withValues(alpha: 0.35))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (m.context != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _ja
                  ? RubyLabel(t.about(m.context!.title), style: JaText.style(size: 11.5, color: CN.textDim), maxLines: 2, overflow: TextOverflow.ellipsis)
                  : BidiText(t.about(m.context!.title), style: TextStyle(fontSize: 11.5, color: CN.textDim), maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          BidiText(m.text, direction: _dirOf(m.text), style: _ja ? _jaStyle.copyWith(fontSize: 15) : _faStyle),
        ]),
      ),
    );
  }

  Widget _thinking() => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          key: const Key('assistant-thinking'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.border)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: CN.accentText)),
            const SizedBox(width: 8),
            _ja ? RubyLabel(t.thinking, style: JaText.style(size: 13, color: CN.textDim)) : Text(t.thinking, style: TextStyle(fontSize: 13, color: CN.textDim)),
          ]),
        ),
      );

  Widget _line(ReplyLine l, AiMessage m) {
    switch (l.kind) {
      case LineKind.blank:
        return const SizedBox(height: 6);
      case LineKind.japanese:
        final words = lookupWordsOf(l.text, m.words);
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: words.isEmpty ? null : () => _pickWord(words),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: RubyLabel(l.text, style: _jaStyle)),
            ),
          ),
        );
      case LineKind.persian:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: SizedBox(
            width: double.infinity,
            child: BidiText(plainRuby(l.text), direction: _dirOf(l.text), style: _ja ? _jaStyle.copyWith(fontSize: 15) : _faStyle, textAlign: TextAlign.start),
          ),
        );
    }
  }

  void _openDict(String q) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DictionaryScreen(initialQuery: q)));

  Future<void> _pickWord(List<String> words) async {
    if (words.length == 1) return _openDict(words.first);
    final q = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: _ja ? RubyLabel(t.pickWord, style: JaText.style(size: 15, weight: FontWeight.w700, color: CN.text)) : Text(t.pickWord, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final w in words)
            ListTile(
              leading: const Icon(Icons.menu_book_rounded),
              title: Text(w, style: JaText.style(size: 17, weight: FontWeight.w600, color: CN.text)),
              onTap: () => Navigator.of(c).pop(w),
            ),
        ]),
      ),
    );
    if (q != null && mounted) _openDict(q);
  }

  Widget _aiBubble(AiMessage m) {
    final lines = splitReply(m.text);
    // each word+reading once (a word can be both furigana in the text and in the word list); unchecked ones are not counted
    final checked = <ReadingNote>[];
    final seenNote = <String>{};
    for (final r in [...m.readings, for (final w in m.words) if (w.reading != null) ReadingNote(w.text, w.reading!, w.check, w.dictReadings)]) {
      if (r.check != ReadingCheck.unchecked && seenNote.add('${r.surface}|${hiraOf(r.reading)}')) checked.add(r);
    }
    final hasReadings = !m.offTopic && !m.refused && (m.readings.isNotEmpty || m.words.any((w) => w.reading != null));
    final ok = checked.where((r) => r.check == ReadingCheck.matches).length;
    final diffs = <ReadingNote>[];
    final seenDiff = <String>{};
    for (final r in checked) {
      if (r.check == ReadingCheck.differs && seenDiff.add(r.surface)) diffs.add(r);
    }
    final small = _ja ? JaText.style(size: 12, color: CN.textDim) : TextStyle(fontSize: 12, color: CN.textDim);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        key: const Key('assistant-answer'),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: m.offTopic ? CN.border : CN.accent.withValues(alpha: 0.5))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(m.offTopic ? Icons.block_rounded : Icons.auto_awesome_rounded, size: 15, color: m.offTopic ? CN.textDim : CN.warning),
            const SizedBox(width: 6),
            Expanded(
              child: _ja
                  ? RubyLabel(m.offTopic ? t.offTopic : t.label, key: const Key('assistant-label'), style: JaText.style(size: 11.5, weight: FontWeight.w800, color: m.offTopic ? CN.textDim : CN.warning))
                  : Text(m.offTopic ? t.offTopic : t.label, key: const Key('assistant-label'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: m.offTopic ? CN.textDim : CN.warning)),
            ),
          ]),
          const SizedBox(height: 6),
          for (final l in lines) _line(l, m),
          if (m.words.isNotEmpty) ...[
            const SizedBox(height: 8),
            _ja ? RubyLabel(t.words, style: small) : Text(t.words, style: small),
            const SizedBox(height: 4),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(spacing: 6, runSpacing: 6, children: [for (final w in m.words) _wordChip(w)]),
            ),
          ],
          if (hasReadings) ...[
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.translate_rounded, size: 14, color: CN.textDim),
              const SizedBox(width: 6),
              Expanded(
                child: _ja
                    ? RubyLabel('${t.readingsAi}${checked.isEmpty ? '' : ' ${t.readingsChecked(ok, checked.length)}'}', key: const Key('assistant-readings'), style: small)
                    : BidiText('${t.readingsAi}${checked.isEmpty ? '' : ' ${t.readingsChecked(ok, checked.length)}'}', key: const Key('assistant-readings'), direction: TextDirection.rtl, style: small),
              ),
            ]),
          ],
          if (diffs.isNotEmpty)
            Container(
              key: const Key('assistant-reading-diff'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: CN.warning.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10), border: Border.all(color: CN.warning.withValues(alpha: 0.45))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.warning_amber_rounded, size: 15, color: CN.warning),
                  const SizedBox(width: 6),
                  Expanded(child: _ja ? RubyLabel(t.differsTitle, style: JaText.style(size: 12, weight: FontWeight.w800, color: CN.text)) : Text(t.differsTitle, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: CN.text))),
                ]),
                for (final d in diffs)
                  Padding(
                    key: Key('assistant-diff-${d.surface}'),
                    padding: const EdgeInsets.only(top: 4),
                    child: Semantics(
                      label: t.differs(d.surface, d.reading, d.dictReadings),
                      excludeSemantics: true,
                      child: Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(d.surface, style: JaText.style(size: 15, weight: FontWeight.w700, color: CN.text)),
                        _diffPart(_ja ? 'AI' : 'هوش مصنوعی', d.reading),
                        _diffPart(_ja ? '辞書《じしょ》' : 'واژه‌نامه', d.dictReadings.join('・')),
                      ]),
                    ),
                  ),
              ]),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: CopyButton(key: const Key('assistant-copy'), text: plainRuby(m.text), label: t.copy, compact: true),
          ),
        ]),
      ),
    );
  }

  Widget _diffPart(String label, String kana) => Row(mainAxisSize: MainAxisSize.min, children: [
        _ja ? RubyLabel('$label：', style: JaText.style(size: 11.5, color: CN.textDim)) : Text('$label: ', style: TextStyle(fontSize: 11.5, color: CN.textDim)),
        Text(kana, textDirection: TextDirection.ltr, style: JaText.style(size: 13.5, weight: FontWeight.w600, color: CN.text)),
      ]);

  Widget _wordChip(AiWord w) {
    final (IconData? icon, Color c) = switch (w.check) {
      ReadingCheck.matches => (Icons.check_circle_rounded, CN.success),
      ReadingCheck.differs => (Icons.warning_amber_rounded, CN.warning),
      ReadingCheck.unchecked => (null, CN.textDim),
    };
    return InkWell(
      key: Key('assistant-word-${w.text}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => _openDict(w.text),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: 0.5))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(w.text, style: JaText.style(size: 15, weight: FontWeight.w700, color: CN.text)),
          if (w.reading != null && !isKanaOnly(w.text)) ...[
            const SizedBox(width: 5),
            Text(w.reading!, style: JaText.style(size: 11.5, color: CN.textDim)),
          ],
          if (w.check == ReadingCheck.unchecked && w.reading != null && !isKanaOnly(w.text)) ...[
            const SizedBox(width: 4),
            Text('AI', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: CN.warning)),
          ],
          if (icon != null) ...[const SizedBox(width: 4), Icon(icon, size: 13, color: c)],
        ]),
      ),
    );
  }

  Widget _errorBox() => Container(
        key: const Key('assistant-error'),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.border)),
        child: Row(children: [
          Icon(_errorOffline ? Icons.cloud_off_rounded : Icons.error_outline_rounded, size: 18, color: CN.textDim),
          const SizedBox(width: 8),
          Expanded(child: _ja ? RubyLabel(_error!, style: JaText.style(size: 12.5, color: CN.text)) : BidiText(_error!, style: TextStyle(fontSize: 12.5, color: CN.text, height: 1.5))),
          if (_lastFailed != null)
            TextButton(
              key: const Key('assistant-retry'),
              onPressed: _busy ? null : () => _send(_lastFailed),
              child: Text(t.retry, style: _ja ? JaText.style(size: 13, weight: FontWeight.w700, color: CN.accentText) : null),
            ),
        ]),
      );

  Widget _contextChip() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        child: Container(
          key: const Key('assistant-context'),
          padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 2, 4),
          decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.accent.withValues(alpha: 0.4))),
          child: Row(children: [
            Icon(Icons.link_rounded, size: 16, color: CN.accentText),
            const SizedBox(width: 6),
            Expanded(
              child: _ja
                  ? RubyLabel(t.about(_ctx!.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: JaText.style(size: 12.5, color: CN.text))
                  : BidiText(t.about(_ctx!.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.text)),
            ),
            IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => _ctx = null)),
          ]),
        ),
      );

  Widget _inputBar(bool online) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                key: const Key('assistant-input'),
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                style: _ja ? JaText.style(size: 15, color: CN.text) : const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: t.hint,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('assistant-send'),
              tooltip: t.send,
              onPressed: _busy ? null : () => _send(),
              icon: Icon(_ja ? Icons.send_rounded : Icons.send_rounded, textDirection: _ja ? TextDirection.ltr : TextDirection.rtl),
            ),
          ]),
        ),
      );
}
