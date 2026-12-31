// «هوش مصنوعی» (Persian side, /ai) / 「AIアシスタント」 (Japanese side, /ja/ai): a chat with an AI helper that only answers
// about this app's subjects (Japanese ⇄ Persian language, translation, grammar, readings, kanji, slang / کنایه /
// proverbs, culture and etiquette, the laws content, study help and quizzes, how to use the app). Not a general chatbot:
// the server answers anything else with a short polite refusal.
//
// Two separate screens (one per side, registered in side_features), the same widgets underneath. Persian text is
// drawn with BidiText, Japanese with RubyLabel (furigana from 漢字《かな》). Every answer carries the label
// «پاسخ هوش مصنوعی — ممکن است اشتباه باشد» / 「AIの回答（まちがいの可能性あり）」; readings come from the model and
// are compared with the app's dictionary (match / differs / not in the dictionary). Tap a Japanese word → dictionary.
//
// Voice (assistant_voice.dart, pronounce/): a speaker button on every answer (+ optional auto-read) reads it sentence
// by sentence, Japanese with the Japanese engine and Persian with the Persian engine, highlighting the sentence being
// read; a mic button types by voice (the phone's own recognizer; the text lands in the box to edit before sending);
// Answers STREAM (server 1.7.7+): the first words show while the model writes, with a blinking cursor, and the voice
// starts on the first finished sentence (assistant_voice.dart reads the rest gaplessly). «حافظه» / 「メモリー」
// (assistant_memory*.dart): notes about the user kept on this phone, sent only while switched on; the AI may suggest
// one («به خاطر بسپارم؟» / 「おぼえておく？」) and the user decides.
// «گفتگوی صوتی» / 「声で会話」 is hands-free (listen → send → read aloud → listen again); «بگو و مقایسه کن» /
// 「まねして言う」 opens the pronunciation lab for a phrase of the answer.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/api/sse.dart' show streamingDisplayText;
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../../audio/speech_input.dart';
import '../dictionary/dictionary_screen.dart';
import '../pronounce/pron_lab.dart';
import '../voice/conversation_logic.dart' show faClock;
import '../../audio/voice_service.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../audio/widgets/speak.dart';
import 'assistant_actions.dart';
import 'assistant_logic.dart';
import 'assistant_memory_screen.dart';
import 'assistant_motion.dart';
import 'assistant_service.dart';
import 'assistant_voice.dart';
import 'assistant_voice_logic.dart';
import '../study/dna_sheet.dart' show withDnaAction, dnaIsTargetLine;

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

bool hasPersianLetters(String s) => _faLetter.hasMatch(s);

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
      ? 'ペルシア語《ご》と日本語《にほんご》のこと（方言《ほうげん》、文字、ことばの歴史《れきし》）、どんな文の翻訳《ほんやく》、文学《ぶんがく》や詩《し》、アニメ・マンガ・歌《うた》のことば、イランと日本の文化《ぶんか》・歴史・社会《しゃかい》、旅行《りょこう》・生活・留学《りゅうがく》・仕事、法律《ほうりつ》、JLPT などの試験《しけん》、アプリの使い方について、なんでも聞けます。アプリに入っていないことでもだいじょうぶです。日本・イラン・この二つの言葉と関係《かんけい》のない話題《わだい》には答えません。'
      : 'هر چیزی درباره‌ی زبان ژاپنی و فارسی (لهجه‌ها، نوشتن، ریشه‌ی واژه‌ها)، ترجمه‌ی هر متنی، ادبیات و شعر، زبان انیمه و مانگا و آهنگ‌ها، فرهنگ و تاریخ و جامعه‌ی ژاپن و ایران، سفر و زندگی و درس و کار آن‌جا، قانون‌ها، آزمون‌هایی مثل JLPT، و طرز کار با برنامه بپرسید؛ حتی اگر در برنامه نباشد. فقط به چیزهایی که به ژاپن، ایران یا این دو زبان ربطی ندارند جواب نمی‌دهد.';
  String get introWarn => ja ? '答《こた》えはAIが書《か》きます。まちがうこともあります。' : 'جواب‌ها را هوش مصنوعی می‌نویسد و ممکن است اشتباه باشد.';
  String get tryThese => ja ? 'たとえば：' : 'مثلاً بپرسید:';
  String get hint => ja ? 'しつもんを書いてください…' : 'سؤالت را بنویس…';
  String get send => ja ? '送る' : 'بفرست';
  String get newChat => ja ? '新しい会話' : 'گفتگوی تازه';
  String get clearHistory => ja ? '履歴《りれき》を消《け》す' : 'پاک کردن تاریخچه';
  String get clearAsk => ja ? 'この会話《かいわ》の履歴《りれき》をすべて消しますか？（この端末《たんまつ》から消えます）' : 'همه‌ی این گفتگو از روی این دستگاه پاک شود؟';
  String get cancel => ja ? 'やめる' : 'نه';
  String get yesClear => ja ? '消す' : 'پاک کن';
  String get quizMe => ja ? 'クイズを出《だ》して' : 'آزمونم کن';
  String get quizMsg => ja ? '今《いま》の話題《わだい》でクイズを1問《もん》出して。' : 'از همین موضوع یک سؤال چهارگزینه‌ای ازم بپرس.';
  String get right => ja ? '正解《せいかい》！' : 'آفرین، درست است!';
  String get wrong => ja ? 'おしい！' : 'نزدیک بود!';
  String rightIs(String c) => ja ? '正解は「$c」' : 'جواب درست: «$c»';
  String get nextQ => ja ? '次の問題' : 'سؤال بعدی';
  String get historyKept => ja ? '会話《かいわ》はこの端末《たんまつ》に保存《ほぞん》されます（次に開いても続きから）。' : 'گفتگو روی همین دستگاه می‌ماند و دفعه‌ی بعد از همین‌جا ادامه می‌دهی.';
  String get playWord => ja ? '聞《き》く' : 'بشنو';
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
  String get readAloud => ja ? '読《よ》み上げ' : 'بلند خواندن';
  String get pause => ja ? '一時停止《いちじていし》' : 'مکث';
  String get stopRead => ja ? '止《と》める' : 'توقف';
  String get autoReadOn => ja ? '答《こた》えを自動《じどう》で読み上げる：オン' : 'خواندن خودکار جواب‌ها: روشن';
  String get autoReadOff => ja ? '答《こた》えを自動《じどう》で読み上げる：オフ' : 'خواندن خودکار جواب‌ها: خاموش';
  String get nowReading => ja ? '読《よ》んでいる文' : 'جمله‌ای که خوانده می‌شود';
  String get practice => ja ? 'まねして言《い》う' : 'بگو و مقایسه کن';
  String get practicePick => ja ? 'どの文を練習《れんしゅう》しますか？' : 'کدام جمله را تمرین کنیم؟';
  String get noPractice => ja ? 'この答《こた》えにはペルシア語《ご》の文がありません。' : 'در این جواب جمله‌ی ژاپنی نیست.';
  String get mic => ja ? '声《こえ》で入力' : 'گفتن به جای نوشتن';
  String get listening => ja ? '聞《き》いています…話してください' : 'دارم گوش می‌دهم… بگو';
  String langName(String l) => l == 'ja' ? (ja ? '日本語' : 'ژاپنی') : (ja ? 'ペルシア語' : 'فارسی');
  String micLangTip(String l) => ja ? 'マイクの言葉《ことば》：${langName(l)}（タップで切《き》りかえ）' : 'زبان میکروفون: ${langName(l)} (بزن تا عوض شود)';
  String get handsFree => ja ? '声《こえ》で会話' : 'گفتگوی صوتی';
  String get handsFreeOn => ja ? '声で会話中：話す → 送る → 答えを聞く → また話す。' : 'گفتگوی صوتی روشن است: بگو ← فرستاده می‌شود ← جواب را بشنو ← دوباره بگو.';
  String get handsFreeStop => ja ? '終《お》わる' : 'تمام';
  String get noVoice => ja ? 'この端末《たんまつ》では声が使えません。' : 'روی این دستگاه صدا در دسترس نیست.';
  String get micError => ja ? '音声認識《おんせいにんしき》がエラーになりました。もう一度話すか、文字で書いてください。' : 'تشخیص گفتار خطا داد. دوباره بگو یا بنویس.';
  String get noMic => ja ? 'マイクの許可《きょか》がありません。' : 'اجازه‌ی میکروفون داده نشده است.';
  String get voiceNew => ja
      ? '新しく：「クイズを出して」、すぐ押せる返事《へんじ》、ことばごとの音声《おんせい》、設定《せってい》ボタン（テーマ・声・速さ・お知らせ）、会話の保存《ほぞん》。'
      : 'تازه: «آزمونم کن»، جواب‌های آماده برای زدن، صدای هر واژه و جمله، دکمه‌ی تنظیمات داخل گفتگو (تم، صدا، سرعت، یادآور) و ماندن گفتگو بعد از بستن برنامه.';
  String get memory => ja ? 'メモリー' : 'حافظه';
  String memoryTip(int n, bool on) => ja
      ? (on ? 'メモリー：オン（$n個）' : 'メモリー：オフ')
      : (on ? 'حافظه: روشن (${faDigitsAlways(n)} یادداشت)' : 'حافظه: خاموش');
  String get rememberAsk => ja ? 'おぼえておく？' : 'به خاطر بسپارم؟';
  String get rememberYes => ja ? 'おぼえる' : 'به خاطر بسپار';
  String get rememberNo => ja ? 'いいえ' : 'نه';
  String get remembered => ja ? 'メモリーに入れました' : 'به حافظه اضافه شد';
  String get memoryIntro => ja
      ? 'メモリー：名前《なまえ》やレベル、目標《もくひょう》をおぼえて、会話《かいわ》がかわっても使《つか》います（この端末《たんまつ》だけに保存）。'
      : 'حافظه: اسم، سطح و هدفت را یادش می‌ماند و در گفتگوهای بعدی هم به کار می‌برد (فقط روی همین گوشی).';
  String get sttHintTitle => ja ? '音声認識《おんせいにんしき》が使えません' : 'تشخیص گفتار در دسترس نیست';
  List<String> get starters => ja
      ? const [
          'ペルシア語《ご》のことわざ「آب که از سر گذشت، چه یک ذرع چه صد ذرع」をやさしく説明《せつめい》して',
          'ハーフェズの詩《し》を一行《いちぎょう》、日本語に訳《やく》して説明して',
          'エザーフェ（ـِ）ってなに？かんたんな例《れい》で',
          'イランに留学《りゅうがく》するとき、生活《せいかつ》で気をつけることは？',
          'テヘランの話し言葉《ことば》と書き言葉のちがいは？',
          'タアーロフ（تعارف）ってどういうこと？',
        ]
      : const [
          'این شعر هایکو را ترجمه و ساده معنی کن: 古池や蛙飛び込む水の音',
          'برای آزمون JLPT N4 چطور درس بخوانم؟',
          'فرق «は» و «が» چیست؟ با مثال ساده',
          'این جمله‌ی انیمه یعنی چه؟ 俺はもう逃げない',
          'لهجه‌ی کانسای با ژاپنی معمولی چه فرقی دارد؟',
          'برای زندگی و کار در ژاپن چه چیزهایی را باید بدانم؟',
        ];
}

// --------------------------------------------------------------------------------------------- view

class AssistantView extends StatefulWidget {
  const AssistantView({super.key, required this.side, this.initialContext, this.service, this.reader, this.speech, this.pronDeps});
  final AppSide side;
  final AssistantContext? initialContext;
  final AssistantService? service;
  /// Tests: the reader (with a fake voice backend), the recognizer and the pronunciation lab's parts.
  final AssistantReader? reader;
  final SpeechInput? speech;
  final PronDeps? pronDeps;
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
  late final AssistantReader _reader = widget.reader ?? AssistantReader();
  SpeechInput get _stt => widget.speech ?? defaultSpeechInput;
  bool _autoRead = false;
  String _micLang = 'fa';
  String _practiceLang = 'ja';
  bool _listening = false;
  bool _handsFree = false;
  /// Messages from this index on were added in this visit (they animate in; loaded history does not).
  int _animateFrom = 1 << 30;

  /// The answer text so far while it streams (raw, ruby markup kept); null when no answer is arriving.
  final ValueNotifier<String?> _streamText = ValueNotifier<String?>(null);

  /// The reader's key for the answer that is still streaming (it becomes the message once it is done).
  Object? _liveKey;
  bool _followPending = false;

  bool get _ja => widget.side == AppSide.ja;
  AiSession get _s => _svc.session(widget.side);

  @override
  void initState() {
    super.initState();
    _ctx = widget.initialContext;
    if (_ctx != null) _input.text = t.defaultQuestion;
    _micLang = sttLangFor(jaSide: _ja);
    _practiceLang = sttLangFor(jaSide: _ja, practice: true);
    _reader.addListener(_onReader);
    _svc.memory.addListener(_onReader);
    unawaited(_svc.memory.ensureLoaded(widget.side));
    unawaited(_svc.warmUp());
    unawaited(_svc.ensureLoaded(widget.side).then((_) {
      if (!mounted) return;
      setState(() => _animateFrom = _s.messages.length);
      _toEnd();
    }));
    unawaited(() async {
      final a = await AssistantVoicePrefs.autoRead(_ja);
      final m = await AssistantVoicePrefs.sttLang(_ja);
      final pr = await AssistantVoicePrefs.sttLang(_ja, practice: true);
      if (mounted) {
        setState(() {
          _autoRead = a;
          _micLang = m;
          _practiceLang = pr;
        });
      }
    }());
  }

  void _onReader() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _handsFree = false;
    _reader.removeListener(_onReader);
    _svc.memory.removeListener(_onReader);
    unawaited(_reader.stop());
    _streamText.dispose();
    if (_listening) unawaited(_stt.stop());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      if (CN.reduceMotion(context)) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      } else {
        // the list builds lazily, so the end it aims at is an estimate: land exactly on the real end afterwards
        unawaited(_scroll.animateTo(_scroll.position.maxScrollExtent, duration: CN.medium, curve: Curves.easeOutCubic).then((_) {
          if (!mounted || !_scroll.hasClients) return;
          final p = _scroll.position;
          if ((p.pixels - p.maxScrollExtent).abs() > 1) _scroll.jumpTo(p.maxScrollExtent);
        }));
      }
    });
  }

  /// While an answer streams: keep its end in view — only when the user is already near the bottom (reading
  /// further up is never interrupted), at most once per frame, as a short glide.
  void _follow() {
    if (_followPending) return;
    _followPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followPending = false;
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      if (p.maxScrollExtent - p.pixels > 160) return;
      if (CN.reduceMotion(context)) {
        _scroll.jumpTo(p.maxScrollExtent);
      } else {
        unawaited(_scroll.animateTo(p.maxScrollExtent, duration: const Duration(milliseconds: 160), curve: Curves.easeOut));
      }
    });
  }

  Future<void> _send([String? preset, String? mode]) async {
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
    final speak = _autoRead || _handsFree;
    final live = Object();
    _streamText.value = '';
    // the question moves into the chat at once (it comes back to the box if sending fails)
    if (preset == null) _input.clear();
    try {
      if (_animateFrom > _s.messages.length) _animateFrom = _s.messages.length;
      if (speak) {
        // the voice starts on the first finished sentence while the rest is still arriving
        _liveKey = live;
        _reader.startLive(live);
      }
      final answer = await _svc.askStream(widget.side, text, context: _ctx, mode: mode, onDelta: (soFar) {
        if (!mounted) return;
        _streamText.value = soFar;
        if (speak) _reader.feedLive(live, soFar);
        _follow();
      });
      if (!mounted) return;
      _streamText.value = null;
      setState(() {
        _ctx = null; // the item goes with the first question only
        _lastFailed = null;
        // the question and the answer were already on screen while it streamed: no second entrance
        _animateFrom = _s.messages.length;
      });
      if (speak) {
        if (answer.offTopic || answer.refused) {
          unawaited(_reader.stop());
        } else {
          _reader.endLive(live, answer, newKey: answer);
        }
      }
      _liveKey = null;
    } on ApiException catch (e) {
      if (!mounted) return;
      _streamText.value = null;
      if (_liveKey != null) unawaited(_reader.stop());
      _liveKey = null;
      setState(() {
        _errorOffline = e.kind == ApiErrorKind.offline;
        _error = switch (e.kind) {
          ApiErrorKind.offline => t.offline,
          ApiErrorKind.serverUnreachable => t.unreachable,
          ApiErrorKind.quotaExhausted => e.resetAt != null ? t.quota(e.resetAt) : t.busy,
          _ => t.failed,
        };
        if (mode == null && _input.text.trim().isEmpty) _input.text = text;
      });
    } catch (_) {
      _streamText.value = null;
      if (_liveKey != null) unawaited(_reader.stop());
      _liveKey = null;
      if (mode == null && _input.text.trim().isEmpty) _input.text = text;
      if (mounted) setState(() => _error = t.failed);
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  // ------------------------------------------------------------------------------------------- voice

  Future<void> _toggleAutoRead() async {
    final v = !_autoRead;
    setState(() => _autoRead = v);
    await AssistantVoicePrefs.setAutoRead(_ja, v);
    if (mounted) showCnSnack(context, rubyBase(v ? t.autoReadOn : t.autoReadOff), icon: v ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded);
  }

  Future<void> _switchMicLang({bool practice = false}) async {
    final next = (practice ? _practiceLang : _micLang) == 'ja' ? 'fa' : 'ja';
    setState(() => practice ? _practiceLang = next : _micLang = next);
    await AssistantVoicePrefs.setSttLang(_ja, next, practice: practice);
  }

  void _sttHint(String lang) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: _ja ? RubyLabel(t.sttHintTitle) : Text(t.sttHintTitle),
        content: _ja ? RubyLabel(sttInstallHintFa(lang), key: const Key('assistant-stt-hint')) : Text(sttInstallHintFa(lang), key: const Key('assistant-stt-hint')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(_ja ? 'はい' : 'باشه'))],
      ),
    );
  }

  /// One listening turn; the words go into the box (to edit) and are returned.
  Future<String?> _listenOnce(String lang) async {
    await _reader.stop();
    if (!await _stt.supports(lang)) {
      if (mounted) _sttHint(lang);
      return null;
    }
    setState(() => _listening = true);
    final r = await _stt.listen(lang, onPartial: (w) {
      if (mounted) _input.text = w;
    });
    if (!mounted) return null;
    setState(() => _listening = false);
    switch (r.outcome) {
      case SttOutcome.text:
        final w = r.text.trim();
        if (w.isEmpty) return null;
        _input.text = w;
        _input.selection = TextSelection.collapsed(offset: w.length);
        return w;
      case SttOutcome.unavailable:
        _sttHint(lang);
      case SttOutcome.noPermission:
        showCnSnack(context, rubyBase(t.noMic), icon: Icons.mic_off_rounded);
      case SttOutcome.error:
        showCnSnack(context, rubyBase(t.micError), icon: Icons.error_outline);
      case SttOutcome.cancelled:
        break;
    }
    return null;
  }

  Future<void> _mic() async {
    if (_listening) {
      await _stt.stop();
      return;
    }
    await _listenOnce(_micLang); // the transcript stays in the box: the user edits and sends
  }

  /// Hands-free: listen → send → the answer is read aloud → listen again, until «تمام» / 「終わる」.
  Future<void> _startHandsFree() async {
    if (_reader.backend == null) {
      showCnSnack(context, rubyBase(t.noVoice), icon: Icons.volume_off_rounded);
      return;
    }
    setState(() => _handsFree = true);
    while (mounted && _handsFree) {
      final said = await _listenOnce(_practiceLang);
      if (!mounted || !_handsFree) break;
      if (said == null) {
        // nothing heard (or no recognizer): stop instead of looping on silence
        setState(() => _handsFree = false);
        break;
      }
      await _send(said);
      if (!mounted || !_handsFree || _error != null) {
        if (mounted) setState(() => _handsFree = false);
        break;
      }
      // wait for the read-aloud to finish
      while (mounted && _handsFree && _reader.playing) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
  }

  Future<void> _stopHandsFree() async {
    setState(() => _handsFree = false);
    if (_listening) await _stt.stop();
    await _reader.stop();
  }

  Future<void> _practice(AiMessage m) async {
    final phrases = practicePhrases(m, jaSide: _ja);
    if (phrases.isEmpty) {
      showCnSnack(context, rubyBase(t.noPractice), icon: Icons.info_outline);
      return;
    }
    await _reader.stop();
    if (!mounted) return;
    if (phrases.length == 1) return openPronLab(context, phrases.first, deps: widget.pronDeps);
    final u = await showModalBottomSheet<SpeechUnit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            _ja ? RubyLabel(t.practicePick, style: JaText.style(size: 16, weight: FontWeight.w800, color: CN.text)) : Text(t.practicePick, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final (i, ph) in phrases.indexed)
              Card(
                key: Key('assistant-practice-$i'),
                child: ListTile(
                  title: ph.lang == 'ja'
                      ? Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerLeft, child: RubyLabel(ph.display, style: JaText.style(size: 16, weight: FontWeight.w600, color: CN.text))))
                      : BidiText(ph.display, direction: TextDirection.rtl, style: TextStyle(fontSize: 16, color: CN.text)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: rubyBase(t.readAloud), icon: const Icon(Icons.volume_up_rounded), onPressed: () => _reader.say(ph)),
                    IconButton(tooltip: '0.75', icon: const Icon(Icons.slow_motion_video_rounded), onPressed: () => _reader.say(ph, rate: 0.75)),
                    const Icon(Icons.chevron_right_rounded),
                  ]),
                  onTap: () => Navigator.of(c).pop(ph),
                ),
              ),
          ]),
        ),
      ),
    );
    if (u != null && mounted) openPronLab(context, u, deps: widget.pronDeps);
  }

  Future<void> _newChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: _ja ? RubyLabel(t.clearHistory) : Text(t.clearHistory),
        content: _ja ? RubyLabel(t.clearAsk) : Text(t.clearAsk),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
          FilledButton(key: const Key('assistant-clear-yes'), onPressed: () => Navigator.pop(c, true), child: Text(_ja ? '消す' : t.yesClear)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _reader.stop();
    await _svc.clearHistory(widget.side);
    if (!mounted) return;
    setState(() {
      _error = null;
      _ctx = null;
      _input.clear();
      _animateFrom = 0;
    });
  }

  Future<void> _applyAction(AiAction a) async {
    final msg = await AiActions.apply(context, a, ja: _ja);
    if (mounted) showCnSnack(context, rubyBase(msg), icon: Icons.check_circle_outline_rounded);
  }

  void _pickQuiz(AiMessage m, int i) {
    final q = m.quiz;
    if (q == null || q.answered) return;
    setState(() => q.picked = i);
    unawaited(_svc.save(widget.side));
  }

  /// A new message slides and fades in from its own side (reduced motion: shown at once).
  Widget _appear(int index, Widget child, {bool fromEnd = false}) => AiAppear(key: ValueKey('appear-$index'), animate: index >= _animateFrom, fromEnd: fromEnd, child: child);

  Future<void> _openMemory() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssistantMemoryScreen(side: widget.side, service: _svc)));
    if (mounted) setState(() {});
  }

  Future<void> _remember(AiMessage m, String note, bool keep) async {
    setState(() {}); // the chip leaves at once
    final added = await _svc.resolveRemember(widget.side, m, note, keep: keep);
    if (!mounted) return;
    setState(() {});
    if (keep && added) showCnSnack(context, rubyBase(t.remembered), icon: Icons.psychology_rounded);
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
          IconButton(
            key: const Key('assistant-autoread'),
            tooltip: rubyBase(_autoRead ? t.autoReadOn : t.autoReadOff),
            isSelected: _autoRead,
            icon: Badge(label: Text(_ja ? '新' : 'جدید', style: const TextStyle(fontSize: 8)), child: Icon(_autoRead ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded)),
            onPressed: _toggleAutoRead,
          ),
          IconButton(
            key: const Key('assistant-handsfree'),
            tooltip: rubyBase(t.handsFree),
            icon: Badge(label: Text(_ja ? '新' : 'جدید', style: const TextStyle(fontSize: 8)), child: Icon(_handsFree ? Icons.headset_off_rounded : Icons.headset_mic_rounded)),
            onPressed: _busy ? null : (_handsFree ? _stopHandsFree : _startHandsFree),
          ),
          IconButton(
            key: const Key('assistant-memory'),
            tooltip: rubyBase(t.memoryTip(_svc.memory.notes(widget.side).length, _svc.memory.enabled(widget.side))),
            onPressed: _openMemory,
            icon: Badge(
              isLabelVisible: _svc.memory.enabled(widget.side) && _svc.memory.notes(widget.side).isNotEmpty,
              label: Text(_ja ? '${_svc.memory.notes(widget.side).length}' : faDigitsAlways(_svc.memory.notes(widget.side).length), style: const TextStyle(fontSize: 9)),
              child: Icon(_svc.memory.enabled(widget.side) ? Icons.psychology_rounded : Icons.psychology_outlined),
            ),
          ),
          if (msgs.isNotEmpty)
            IconButton(key: const Key('assistant-new'), tooltip: rubyBase(t.clearHistory), icon: const Icon(Icons.delete_sweep_outlined), onPressed: _busy ? null : _newChat),
          const NetIndicator(compact: true),
        ],
      ),
      body: Column(children: [
        if (!online) _banner(t.offline, Icons.cloud_off_rounded, key: const Key('assistant-offline')),
        Expanded(
          child: msgs.isEmpty && !_busy
              ? _intro()
              : Builder(builder: (context) {
                  // the user's question shows at once while its answer streams (it joins the chat when done)
                  final pending = _busy && _lastFailed != null ? _lastFailed : null;
                  final extra = [
                    if (pending != null) 'pending',
                    if (_busy) 'stream',
                    if (!_busy && msgs.isNotEmpty && !msgs.last.isUser) 'quick',
                  ];
                  return ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    itemCount: msgs.length + extra.length,
                    itemBuilder: (context, i) {
                      if (i < msgs.length) {
                        final m = msgs[i];
                        return RepaintBoundary(key: ValueKey('msg-$i-${m.isUser}'), child: _appear(i, m.isUser ? _userBubble(m) : _aiBubble(m), fromEnd: m.isUser));
                      }
                      return switch (extra[i - msgs.length]) {
                        'pending' => _appear(msgs.length, _userBubble(AiMessage.user(pending!, context: _ctx)), fromEnd: true),
                        'stream' => _appear(msgs.length + 1, _streamingBubble()),
                        _ => _quickReplies(msgs.last),
                      };
                    },
                  );
                }),
        ),
        if (_error != null) _errorBox(),
        if (_ctx != null) _contextChip(),
        if (_handsFree) _handsFreeBar(),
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
            const SizedBox(height: 8),
            Row(key: const Key('assistant-voice-new'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              FeatureNewBadge(ja: _ja),
              const SizedBox(width: 8),
              Expanded(child: _ja ? RubyLabel(t.voiceNew, style: JaText.style(size: 12.5, color: CN.text)) : BidiText(t.voiceNew, style: TextStyle(fontSize: 12.5, color: CN.text, height: 1.5))),
            ]),
            const SizedBox(height: 8),
            InkWell(
              key: const Key('assistant-memory-intro'),
              borderRadius: BorderRadius.circular(10),
              onTap: _openMemory,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.psychology_rounded, size: 17, color: CN.accentText),
                const SizedBox(width: 8),
                Expanded(child: _ja ? RubyLabel(t.memoryIntro, style: JaText.style(size: 12.5, color: CN.text)) : BidiText(t.memoryIntro, style: TextStyle(fontSize: 12.5, color: CN.text, height: 1.5))),
                Icon(Icons.chevron_right_rounded, size: 18, color: CN.textDim),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _ja ? RubyLabel(t.tryThese, style: JaText.style(size: 13, weight: FontWeight.w700, color: CN.textDim)) : Text(t.tryThese, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: CN.textDim)),
        const SizedBox(height: 6),
        for (final (i, q) in t.starters.indexed)
          AiAppear(
            delay: Duration(milliseconds: 50 * i),
            child: Padding(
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

  /// The answer while it arrives: typing dots until the first words, then the words with a blinking cursor at the
  /// end. Only this bubble rebuilds on each new piece (ValueListenableBuilder), the rest of the chat stays still.
  Widget _streamingBubble() => Align(
        alignment: AlignmentDirectional.centerStart,
        child: RepaintBoundary(
          child: ValueListenableBuilder<String?>(
            valueListenable: _streamText,
            builder: (context, raw, _) {
              final text = streamingDisplayText(raw ?? '').trimRight();
              final dim = _ja ? JaText.style(size: 12.5, color: CN.textDim) : TextStyle(fontSize: 12.5, color: CN.textDim);
              return AnimatedSize(
                duration: CN.reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: AlignmentDirectional.topStart,
                child: Container(
                  key: const Key('assistant-thinking'),
                  width: text.isEmpty ? null : double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.accent.withValues(alpha: text.isEmpty ? 0.25 : 0.5))),
                  child: text.isEmpty
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          const AiTypingDots(),
                          const SizedBox(width: 10),
                          _ja ? RubyLabel(t.thinking, style: dim) : Text(t.thinking, style: dim),
                        ])
                      : Column(key: const Key('assistant-streaming'), crossAxisAlignment: CrossAxisAlignment.start, children: [
                          for (final l in splitReply(text)) _streamLine(l),
                          Align(alignment: AlignmentDirectional.centerEnd, child: AiStreamCursor(height: _ja ? 18 : 17)),
                        ]),
                ),
              );
            },
          ),
        ),
      );

  /// One line of a streaming answer (no buttons yet: they come with the finished answer).
  Widget _streamLine(ReplyLine l) => switch (l.kind) {
        LineKind.blank => const SizedBox(height: 6),
        LineKind.japanese => Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: RubyLabel(l.text, style: _jaStyle)))),
        LineKind.persian => SizedBox(width: double.infinity, child: BidiText(plainRuby(l.text), direction: _dirOf(l.text), style: _ja ? _jaStyle.copyWith(fontSize: 15) : _faStyle, textAlign: TextAlign.start)),
      };

  Widget _line(ReplyLine l, AiMessage m, {bool active = false}) {
    final w = withDnaAction(_line0(l, m), rubyBase(l.text), enabled: !m.offTopic && !m.refused && dnaIsTargetLine(rubyBase(l.text)));
    if (!active) return w;
    return Container(
      key: const Key('assistant-reading-line'),
      decoration: BoxDecoration(color: CN.audio.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.audio.withValues(alpha: 0.5))),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: w,
    );
  }

  Widget _line0(ReplyLine l, AiMessage m) {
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
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                  if (!m.offTopic && !m.refused)
                    SpeakButton(key: Key('assistant-line-play-${l.text.hashCode}'), size: 26, tooltip: rubyBase(t.playWord), request: () => SpeakRequest(rubyBase(l.text), key: 'ai-line:${l.text}')),
                  const SizedBox(width: 4),
                  Flexible(child: RubyLabel(l.text, style: _jaStyle)),
                ]),
              ),
            ),
          ),
        );
      case LineKind.persian:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: SizedBox(
            width: double.infinity,
            child: _ja && hasPersianLetters(l.text) && !m.offTopic && !m.refused
                // Japanese side: a Persian example line gets its own play button (Persian voice)
                ? Directionality(
                    textDirection: TextDirection.rtl,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                      FaSpeakButton(plainRuby(l.text), key: Key('assistant-fa-line-${l.text.hashCode}'), size: 26),
                      const SizedBox(width: 4),
                      Expanded(child: BidiText(plainRuby(l.text), direction: _dirOf(l.text), style: _jaStyle.copyWith(fontSize: 15), textAlign: TextAlign.start)),
                    ]),
                  )
                : BidiText(plainRuby(l.text), direction: _dirOf(l.text), style: _ja ? _jaStyle.copyWith(fontSize: 15) : _faStyle, textAlign: TextAlign.start),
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
    final reading = _reader.isReading(m);
    final cur = reading && _reader.current >= 0 && _reader.current < _reader.units.length ? _reader.units[_reader.current] : null;
    // every line of the sentences being read now (one request can hold a few sentences of one language)
    final activeLines = <int>{
      if (cur != null)
        for (var k = _reader.current; k < _reader.currentEnd.clamp(_reader.current + 1, _reader.units.length); k++) _reader.units[k].line,
    };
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
          for (final (i, l) in lines.indexed) _line(l, m, active: reading && activeLines.contains(i)),
          if (reading && cur != null) _nowReading(cur),
          if (m.quiz != null) _quizCard(m),
          if (m.remember.isNotEmpty && _svc.memory.enabled(widget.side)) _rememberCard(m),
          if (m.actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final a in m.actions)
                  FilledButton.tonalIcon(
                    key: Key('assistant-action-${a.type}'),
                    onPressed: () => _applyAction(a),
                    icon: const Icon(Icons.settings_suggest_rounded, size: 18),
                    label: _ja ? RubyLabel(AiActions.label(a, ja: true), style: JaText.style(size: 13, weight: FontWeight.w700, color: CN.text)) : Text(AiActions.label(a, ja: false)),
                  ),
              ]),
            ),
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
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, children: [
            if (!m.offTopic && !m.refused) ...[
              IconButton(
                key: const Key('assistant-speak'),
                tooltip: rubyBase(reading && _reader.playing ? t.pause : t.readAloud),
                visualDensity: VisualDensity.compact,
                color: CN.audio,
                icon: Icon(reading && _reader.playing ? Icons.pause_circle_filled_rounded : Icons.volume_up_rounded),
                onPressed: () => reading && _reader.playing ? _reader.pause() : _reader.play(m, m),
              ),
              if (reading)
                IconButton(key: const Key('assistant-speak-stop'), tooltip: rubyBase(t.stopRead), visualDensity: VisualDensity.compact, icon: const Icon(Icons.stop_rounded), onPressed: _reader.stop),
              TextButton.icon(
                key: const Key('assistant-practice'),
                onPressed: () => _practice(m),
                icon: const Icon(Icons.record_voice_over_outlined, size: 18),
                label: Row(mainAxisSize: MainAxisSize.min, children: [
                  _ja ? RubyLabel(t.practice, style: JaText.style(size: 12.5, weight: FontWeight.w700, color: CN.accentText)) : Text(t.practice, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: CN.accentText)),
                  const SizedBox(width: 4),
                  FeatureNewBadge(ja: _ja),
                ]),
              ),
            ],
            CopyButton(key: const Key('assistant-copy'), text: plainRuby(m.text), label: t.copy, compact: true),
          ]),
          if (reading && _reader.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _ja ? RubyLabel(_reader.error!, style: JaText.style(size: 12, color: CN.warning)) : BidiText(_reader.error!, style: TextStyle(fontSize: 12, color: CN.warning)),
            ),
        ]),
      ),
    );
  }

  /// «به خاطر بسپارم؟» / 「おぼえておく？」: what the AI noticed about the user; saved only when the user taps.
  Widget _rememberCard(AiMessage m) => AiAppear(
        key: ValueKey('remember-${identityHashCode(m)}'),
        child: Container(
          key: const Key('assistant-remember'),
          width: double.infinity,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.accent.withValues(alpha: 0.35))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.psychology_rounded, size: 17, color: CN.accentText),
              const SizedBox(width: 6),
              Expanded(child: _ja ? RubyLabel(t.rememberAsk, style: JaText.style(size: 12.5, weight: FontWeight.w800, color: CN.text)) : Text(t.rememberAsk, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: CN.text))),
            ]),
            for (final (i, note) in m.remember.indexed)
              AiStagger(
                index: i,
                child: Padding(
                  key: Key('assistant-remember-$i'),
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Expanded(
                      child: _ja
                          ? RubyLabel('「$note」', style: JaText.style(size: 14, weight: FontWeight.w600, color: CN.text))
                          : BidiText('«$note»', direction: TextDirection.rtl, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: CN.text)),
                    ),
                    TextButton(key: Key('assistant-remember-no-$i'), onPressed: () => _remember(m, note, false), child: Text(t.rememberNo, style: _ja ? JaText.style(size: 12.5, color: CN.textDim) : TextStyle(fontSize: 12.5, color: CN.textDim))),
                    FilledButton.tonal(
                      key: Key('assistant-remember-yes-$i'),
                      onPressed: () => _remember(m, note, true),
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                      child: Text(t.rememberYes, style: _ja ? JaText.style(size: 12.5, weight: FontWeight.w700, color: CN.text) : const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
      );

  Widget _nowReading(SpeechUnit u) => Container(
        key: const Key('assistant-now-reading'),
        width: double.infinity,
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: CN.audio.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.graphic_eq_rounded, size: 15, color: CN.audio),
            const SizedBox(width: 6),
            Expanded(child: _ja ? RubyLabel(t.nowReading, style: JaText.style(size: 11.5, weight: FontWeight.w700, color: CN.textDim)) : Text(t.nowReading, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: CN.textDim))),
            if (_reader.engine.isNotEmpty) Text(_reader.engine, style: TextStyle(fontSize: 10.5, color: CN.textFaint)),
          ]),
          const SizedBox(height: 4),
          u.lang == 'ja'
              ? Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerLeft, child: RubyLabel(u.display, style: _jaStyle.copyWith(fontWeight: FontWeight.w700))))
              : SizedBox(width: double.infinity, child: BidiText(u.display, direction: TextDirection.rtl, style: _faStyle.copyWith(fontWeight: FontWeight.w700))),
        ]),
      );

  Widget _handsFreeBar() => Container(
        key: const Key('assistant-handsfree-bar'),
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
        padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
        decoration: BoxDecoration(color: CN.audio.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.audio.withValues(alpha: 0.45))),
        child: Row(children: [
          Icon(_listening ? Icons.mic_rounded : (_reader.playing ? Icons.volume_up_rounded : Icons.hourglass_top_rounded), size: 18, color: CN.audio),
          const SizedBox(width: 8),
          Expanded(child: _ja ? RubyLabel(_listening ? t.listening : t.handsFreeOn, style: JaText.style(size: 12.5, color: CN.text)) : BidiText(_listening ? t.listening : t.handsFreeOn, style: TextStyle(fontSize: 12.5, color: CN.text))),
          ActionChip(
            key: const Key('assistant-practice-lang'),
            label: Text(t.langName(_practiceLang), style: TextStyle(fontSize: 11.5, fontFamilyFallback: const ['Noto Sans JP'], color: CN.text)),
            onPressed: () => _switchMicLang(practice: true),
          ),
          TextButton(key: const Key('assistant-handsfree-stop'), onPressed: _stopHandsFree, child: _ja ? RubyLabel(t.handsFreeStop) : Text(t.handsFreeStop)),
        ]),
      );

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
          const SizedBox(width: 2),
          InkResponse(
            key: Key('assistant-word-play-${w.text}'),
            radius: 16,
            onTap: () => VoiceService.maybe?.toggle(SpeakRequest(w.text, key: 'ai-word:${w.text}')),
            child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.volume_up_rounded, size: 16, color: CN.audio)),
          ),
        ]),
      ),
    );
  }

  Widget _quickReplies(AiMessage m) {
    final qs = [...m.quickReplies];
    if (m.quiz != null && m.quiz!.answered) qs.insert(0, t.nextQ);
    if (!m.offTopic && !qs.contains(rubyBase(t.quizMe))) qs.add(rubyBase(t.quizMe));
    return _appear(
      _s.messages.length,
      Padding(
        key: const Key('assistant-quick-replies'),
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (i, q) in qs.indexed)
            AiStagger(
              index: i,
              child: ActionChip(
              key: Key('assistant-quick-$i'),
              avatar: Icon(q == rubyBase(t.quizMe) || q == t.nextQ ? Icons.quiz_rounded : Icons.reply_rounded, size: 16, color: CN.accentText),
              label: _ja ? RubyLabel(q, style: JaText.style(size: 13, color: CN.text)) : Text(q, style: TextStyle(fontSize: 13, color: CN.text)),
              onPressed: _busy ? null : () => (q == rubyBase(t.quizMe) || q == t.nextQ) ? _send(rubyBase(t.quizMsg), 'quiz') : _send(rubyBase(q)),
            ),
            ),
        ]),
      ),
    );
  }

  Widget _quizCard(AiMessage m) {
    final q = m.quiz!;
    Widget txt(String s, {double size = 15, FontWeight w = FontWeight.w600, Color? c}) {
      final jaLine = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]').hasMatch(s) && !RegExp(r'[\u0600-\u06ff]').hasMatch(s);
      return jaLine || _ja ? RubyLabel(s, style: JaText.style(size: size, weight: w, color: c ?? CN.text)) : BidiText(s, style: TextStyle(fontSize: size, fontWeight: w, color: c ?? CN.text));
    }

    return Container(
      key: const Key('assistant-quiz'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.accent.withValues(alpha: 0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.quiz_rounded, size: 18, color: CN.accentText),
          const SizedBox(width: 6),
          Expanded(child: txt(q.question, size: 15.5, w: FontWeight.w800)),
        ]),
        const SizedBox(height: 8),
        for (final (i, c) in q.choices.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: OutlinedButton(
              key: Key('assistant-quiz-choice-$i'),
              style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                backgroundColor: !q.answered ? null : (i == q.answer ? CN.success.withValues(alpha: 0.16) : (i == q.picked ? CN.error.withValues(alpha: 0.14) : null)),
                side: BorderSide(color: !q.answered ? CN.border : (i == q.answer ? CN.success : (i == q.picked ? CN.error : CN.border))),
              ),
              onPressed: q.answered ? null : () => _pickQuiz(m, i),
              child: Row(children: [
                Text('${i + 1}. ', style: TextStyle(fontWeight: FontWeight.w800, color: CN.textDim)),
                Expanded(child: txt(c, size: 14.5, w: FontWeight.w500)),
                if (q.answered && i == q.answer) Icon(Icons.check_circle_rounded, size: 18, color: CN.success),
                if (q.answered && i == q.picked && i != q.answer) Icon(Icons.cancel_rounded, size: 18, color: CN.error),
              ]),
            ),
          ),
        if (q.answered)
          Padding(
            key: const Key('assistant-quiz-result'),
            padding: const EdgeInsets.only(top: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              txt(q.correct ? t.right : '${t.wrong} ${t.rightIs(q.choices[q.answer])}', size: 14, w: FontWeight.w800, c: q.correct ? CN.success : CN.warning),
              if (q.explain.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: txt(q.explain, size: 13.5, w: FontWeight.w400)),
            ]),
          ),
      ]),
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
            Column(mainAxisSize: MainAxisSize.min, children: [
              AiPulse(
                active: _listening,
                child: IconButton(
                key: const Key('assistant-mic'),
                tooltip: rubyBase(t.mic),
                isSelected: _listening,
                color: _listening ? CN.error : null,
                icon: Icon(_listening ? Icons.stop_circle_rounded : Icons.mic_none_rounded),
                onPressed: _busy || _handsFree ? null : _mic,
              ),
              ),
              InkWell(
                key: const Key('assistant-mic-lang'),
                borderRadius: BorderRadius.circular(8),
                onTap: _listening ? null : () => _switchMicLang(),
                child: Tooltip(
                  message: rubyBase(t.micLangTip(_micLang)),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(_micLang == 'ja' ? 'JA' : 'FA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: CN.textDim))),
                ),
              ),
            ]),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                key: const Key('assistant-input'),
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                style: _ja ? JaText.style(size: 15, color: CN.text) : const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: _listening ? rubyBase(t.listening) : t.hint,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                ),
              ),
            ),
            IconButton(
              key: const Key('assistant-quiz-me'),
              tooltip: rubyBase(t.quizMe),
              icon: const Icon(Icons.quiz_outlined),
              onPressed: _busy ? null : () => _send(rubyBase(t.quizMsg), 'quiz'),
            ),
            IconButton.filled(
              key: const Key('assistant-send'),
              tooltip: t.send,
              onPressed: _busy ? null : () => _send(),
              icon: AnimatedSwitcher(
                duration: CN.reduceMotion(context) ? Duration.zero : CN.fast,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                child: _busy
                    ? (CN.reduceMotion(context)
                        ? const Icon(Icons.hourglass_top_rounded, key: ValueKey('busy'))
                        : SizedBox(key: const ValueKey('busy'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: CN.textDim)))
                    : Icon(Icons.send_rounded, key: const ValueKey('send'), textDirection: _ja ? TextDirection.ltr : TextDirection.rtl),
              ),
            ),
          ]),
        ),
      );
}
