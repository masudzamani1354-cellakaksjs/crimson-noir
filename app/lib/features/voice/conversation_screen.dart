// «مکالمه» — talk with a Japanese person: type or speak on both sides. Persian (or English) ⇄ Japanese.
// Two layouts: chat (default) and face-to-face split screen. Turning the Japanese speaker's half upside down (180°,
// for someone sitting opposite) is a separate toggle, OFF by default (feedback 2026-12-25); both choices are kept.
// New messages slide in from their side, the face-to-face halves cross-fade, the chat follows the newest message and a
// «در حال ترجمه…» bubble shows while waiting; all of it is plain under reduced motion (MediaQuery.disableAnimations).
// One /v1/converse call gives the transcript, the faithful translation, alignment segments (karaoke) and ≥12
// variants («حالت‌های دیگه»). Japanese is spoken; Persian is shown only (never spoken).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../audio/speech_input.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/services.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../core/widgets/cn_widgets.dart';

class Turn {
  Turn({required this.mine, required this.data});
  final bool mine; // true = the tourist (fa/en), false = the Japanese speaker
  final Map<String, dynamic> data;
  String get ja => data['japanese'] as String? ?? '';
  String get fa => data['persian'] as String? ?? '';
  String get en => data['english'] as String? ?? '';
  String get transcript => data['transcript'] as String? ?? '';
  List<Map<String, dynamic>> get segments => ((data['segments'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get variants => ((data['variants'] as List?) ?? const []).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, this.api, this.speech, this.geminiFallback});
  final VoiceApi? api;

  /// The phone's speech recognizer (tests pass a fake).
  final SpeechInput? speech;

  /// Overrides VoicePrefs.sttGeminiFallback (tests).
  final bool? geminiFallback;
  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  bool _split = false;
  bool _flip = false; // the Japanese half upside down (face-to-face only); off by default
  bool _english = false;
  bool _autoSpeak = true;
  final List<Turn> _turns = [];
  bool _busy = false;
  bool? _pendingMine; // which side is waiting for /v1/converse
  String? _error;
  final _scroll = ScrollController();

  static const _kSplit = 'conv.split', _kFlip = 'conv.flip';

  @override
  void initState() {
    super.initState();
    _restore();
    // the reply is spoken as soon as it arrives: have the engine and the chosen voice ready before that
    unawaited(VoiceService.maybe?.warmUp());
  }

  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _split = p.getBool(_kSplit) ?? false;
        _flip = p.getBool(_kFlip) ?? false;
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kSplit, _split);
      await p.setBool(_kFlip, _flip);
    } catch (_) {}
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Follows the newest message in the chat (a jump under reduced motion).
  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (CN.reduceMotion(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
      }
    });
  }

  VoiceApi? get _api => widget.api ?? (AppServices.isReady && AppServices.I.api is VoiceApi ? AppServices.I.api as VoiceApi : null);

  SpeechInput get _speech => widget.speech ?? DeviceSpeechInput.I;
  bool get _geminiFallback => widget.geminiFallback ?? VoiceService.maybe?.prefs.sttGeminiFallback ?? false;

  /// [stt]: typed | device (the phone recognized the speech; text only) | gemini (audio fallback).
  Future<void> _send({required bool mine, String? text, String? audioB64, String stt = 'typed'}) async {
    final api = _api;
    if (_busy) return;
    if (api == null) {
      // was a silent no-op (a dead send button) when the server is not set up
      setState(() => _error = 'سرور تنظیم نشده یا سرویس مکالمه در دسترس نیست. آدرس سرور را در «تنظیمات» وارد کنید.');
      return;
    }
    setState(() {
      _busy = true;
      _pendingMine = mine;
      _error = null;
    });
    _toBottom();
    try {
      final body = <String, dynamic>{
        'from': mine ? (_english ? 'en' : 'fa') : 'ja',
        'to': mine ? 'ja' : (_english ? 'en' : 'fa'),
        // fast call: translation only (variants are fetched when «حالت‌های دیگه» is tapped), so the text shows
        // and the Japanese starts playing as soon as possible (feedback 2026-12-26: conversation far too slow)
        'want_variants': false,
        'context': [for (final t in _turns.reversed.take(4).toList().reversed) {'who': t.mine ? 'me' : 'them', 'text': t.mine ? t.transcript : t.ja}],
        if (text != null) 'text': text,
        if (audioB64 != null && text == null) 'audio': {'mime': 'audio/wav', 'data': audioB64},
        'stt': audioB64 != null && text == null ? 'gemini' : stt,
      };
      if (stt != 'typed') unawaited(VoiceService.maybe?.prefs.count(audioB64 != null ? 'stt_gemini' : 'stt_device'));
      final j = await api.converse(body);
      final turn = Turn(mine: mine, data: j);
      setState(() => _turns.add(turn));
      _toBottom();
      if (_autoSpeak && mine && turn.ja.isNotEmpty) {
        unawaited(VoiceService.maybe?.speak(SpeakRequest(turn.ja)));
      }
    } on ApiException catch (e) {
      setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      setState(() => _error = 'خطا: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingMine = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مکالمه'),
        actions: [
          const VoiceMenuButton(),
          IconButton(
            key: const Key('conv-layout'),
            tooltip: _split ? 'حالت چت' : 'حالت روبه‌رو',
            icon: Icon(_split ? Icons.chat_rounded : Icons.splitscreen_rounded),
            onPressed: () {
              setState(() => _split = !_split);
              _save();
            },
          ),
          PopupMenuButton<String>(
            key: const Key('conv-menu'),
            onSelected: (v) {
              setState(() {
                if (v == 'flip') _flip = !_flip;
                if (v == 'en') _english = !_english;
                if (v == 'auto') _autoSpeak = !_autoSpeak;
                if (v == 'clear') _turns.clear();
              });
              if (v == 'flip') _save();
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(key: const Key('conv-flip'), value: 'flip', checked: _flip, child: const Text('نیمه‌ی ژاپنی وارونه (روبه‌رو)')),
              CheckedPopupMenuItem(value: 'en', checked: _english, child: const Text('زبان من: انگلیسی')),
              CheckedPopupMenuItem(value: 'auto', checked: _autoSpeak, child: const Text('پخش خودکار ژاپنی')),
              const PopupMenuItem(value: 'clear', child: Text('پاک کردن گفتگو')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          if (_error != null) Padding(padding: const EdgeInsets.all(8), child: WarnNote(text: _error!)),
          if (_busy) LinearProgressIndicator(minHeight: 2, color: CN.audio),
          Expanded(
            child: AnimatedSwitcher(
              duration: CN.reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(key: ValueKey('layout-$_split-$_flip'), child: _split ? _splitView() : _chatView()),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _splitView() {
    final last = _turns.isEmpty ? null : _turns.last;
    return Column(children: [
      // The Japanese speaker's half; upside down (facing someone opposite) only when that toggle is on.
      Expanded(
        child: RotatedBox(
          key: const Key('ja-half'),
          quarterTurns: _flip ? 2 : 0,
          child: Container(
            color: CN.surface.withValues(alpha: 0.6),
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  _swap(last != null && last.mine ? KeyedSubtree(key: ObjectKey(last), child: _bigJa(last)) : const _Hint(key: ValueKey('hint-ja'), ja: '日本語で話してください。', fa: 'طرف ژاپنی: اینجا بنویسید یا میکروفون را بزنید')),
                  if (_busy && _pendingMine == false) const _Thinking(mine: false),
                ]),
              ),
              _InputBar(lang: 'ja', busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: false, text: t, stt: stt), onAudio: (b) => _send(mine: false, audioB64: b)),
            ]),
          ),
        ),
      ),
      Container(height: 2, color: CN.primary.withValues(alpha: 0.6)),
      Expanded(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(14), children: [
              _swap(last != null ? KeyedSubtree(key: ObjectKey(last), child: _turnCard(last)) : const _Hint(key: ValueKey('hint-me'), ja: '', fa: 'به فارسی بنویسید یا بگویید؛ ترجمه‌ی ژاپنی برای طرف مقابل نشان داده و خوانده می‌شود.')),
              if (_busy && _pendingMine == true) const _Thinking(mine: true),
            ]),
          ),
          _InputBar(lang: _english ? 'en' : 'fa', busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: true, text: t, stt: stt), onAudio: (b) => _send(mine: true, audioB64: b)),
        ]),
      ),
    ]);
  }

  /// Cross-fade + slight zoom when the shown message changes (instant under reduced motion).
  Widget _swap(Widget child) => AnimatedSwitcher(
    duration: CN.reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 380),
    switchInCurve: Curves.easeOutBack,
    transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: c)),
    child: child,
  );

  Widget _bigJa(Turn t) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    KaraokeBlock(japanese: t.ja, jaSize: 24, romajiSize: 15, segmentsJa: [for (final s in t.segments) s['ja'] as String? ?? ''], segmentsFa: const []),
  ]);

  Widget _chatView() => Column(children: [
    Expanded(
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.all(12),
        children: [
          if (_turns.isEmpty) const _Hint(ja: '', fa: 'جمله‌ی خود را به فارسی بنویسید یا بگویید. برای جمله‌ی طرف ژاپنی، دکمه‌ی 🇯🇵 را بزنید.'),
          for (final t in _turns)
            Align(
              key: ObjectKey(t),
              alignment: t.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _MessageIn(mine: t.mine, child: _turnCard(t))),
            ),
          if (_busy && _pendingMine != null)
            Align(alignment: _pendingMine! ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd, child: _Thinking(mine: _pendingMine!)),
        ],
      ),
    ),
    _InputBar(lang: _english ? 'en' : 'fa', busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: true, text: t, stt: stt), onAudio: (b) => _send(mine: true, audioB64: b)),
    _InputBar(lang: 'ja', busy: _busy, compact: true, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: false, text: t, stt: stt), onAudio: (b) => _send(mine: false, audioB64: b)),
  ]);

  Widget _turnCard(Turn t) {
    final segJa = [for (final s in t.segments) s['ja'] as String? ?? ''];
    final segFa = [for (final s in t.segments) s['fa'] as String? ?? ''];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: t.mine ? CN.primary.withValues(alpha: 0.12) : CN.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: (t.mine ? CN.primary : CN.audio).withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.mine ? 'شما گفتید: ${t.transcript}' : '相手: ${t.transcript}', style: TextStyle(fontSize: 12, color: CN.text.withValues(alpha: 0.6))),
        const SizedBox(height: 6),
        KaraokeBlock(japanese: t.ja, persian: t.fa, segmentsJa: segJa, segmentsFa: segFa),
        if (_english && t.en.isNotEmpty) Text(t.en, style: TextStyle(fontSize: 12.5, color: CN.text.withValues(alpha: 0.6)), textDirection: TextDirection.ltr),
        for (final n in ((t.data['notes_fa'] as List?) ?? const [])) GoldNote(text: n as String),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: Key('variants-${_turns.indexOf(t)}'),
            onPressed: _variantsLoading.contains(t) ? null : () => _openVariants(t),
            icon: _variantsLoading.contains(t)
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: CN.audio))
                : Icon(Icons.theater_comedy_rounded, color: CN.audio),
            label: Text(t.variants.isEmpty ? 'حالت‌های دیگه' : 'حالت‌های دیگه (${t.variants.length})'),
          ),
        ),
      ]),
    );
  }

  final Set<Turn> _variantsLoading = {};

  /// Variants are a second, on-demand call (the main call stays small and fast).
  Future<void> _openVariants(Turn t) async {
    if (t.variants.isNotEmpty) return _showVariants(t);
    final api = _api;
    if (api == null) return;
    setState(() => _variantsLoading.add(t));
    try {
      final j = await api.converse({
        'from': t.mine ? (_english ? 'en' : 'fa') : 'ja',
        'to': t.mine ? 'ja' : (_english ? 'en' : 'fa'),
        'want_variants': true,
        'text': t.transcript,
        'stt': 'typed',
        'context': const [],
      });
      t.data['variants'] = j['variants'];
      if (mounted) _showVariants(t);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      if (mounted) setState(() => _error = 'خطا: $e');
    } finally {
      if (mounted) setState(() => _variantsLoading.remove(t));
    }
  }

  void _showVariants(Turn t) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: CN.bg,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.9,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, sheetBottomInset(ctx)),
          children: [
            const Text('همین جمله با لحن‌های دیگر', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final v in t.variants)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
                decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(v['label_fa'] as String? ?? v['style'] as String, style: TextStyle(color: CN.accentText, fontWeight: FontWeight.w800)),
                  KaraokeBlock(
                    japanese: v['ja'] as String,
                    persian: v['fa'] as String?,
                    jaSize: 17,
                    voice: (VoiceService.maybe?.prefs.selection ?? const VoiceSelection()).copyWith(emotion: _emotionFor(v['emotion'] as String? ?? 'neutral')),
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  String _emotionFor(String e) {
    final slot = VoiceService.maybe?.catalog.slot(VoiceService.maybe!.prefs.selection.slot);
    return slot != null && slot.emotions.containsKey(e) ? e : 'neutral';
  }
}

/// A new message's entrance: fades in, rises and slides in from its own side with a soft settle. Runs once per message
/// (each message keeps its element), and not at all under reduced motion.
class _MessageIn extends StatelessWidget {
  const _MessageIn({required this.mine, required this.child});
  final bool mine;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // «start» side = mine; in RTL start is the right edge (+x)
    final fromStart = rtl ? 0.12 : -0.12;
    return MotionGate(
      animate: (w) => w
          .animate()
          .fadeIn(duration: 300.ms, curve: Curves.easeOut)
          .slideX(begin: mine ? fromStart : -fromStart, end: 0, duration: 420.ms, curve: Curves.easeOutCubic)
          .slideY(begin: 0.10, end: 0, duration: 420.ms, curve: Curves.easeOutCubic)
          .scaleXY(begin: 0.97, end: 1, duration: 480.ms, curve: Curves.easeOutBack),
      child: child,
    );
  }
}

/// «در حال ترجمه…» bubble on the waiting side (the loader is static under reduced motion).
class _Thinking extends StatelessWidget {
  const _Thinking({required this.mine});
  final bool mine;
  @override
  Widget build(BuildContext context) => Container(
    key: const Key('conv-thinking'),
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: (mine ? CN.primary : CN.audio).withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: (mine ? CN.primary : CN.audio).withValues(alpha: 0.30)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      const CNLoader(size: 12),
      const SizedBox(width: 8),
      Text(mine ? 'در حال ترجمه…' : '翻訳中…', style: TextStyle(fontSize: 12.5, color: CN.textDim)),
    ]),
  ).stagger(0, stepMs: 0);
}

class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.ja, required this.fa});
  final String ja, fa;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(children: [
      if (ja.isNotEmpty) Text(ja, style: const TextStyle(fontFamily: CN.jaFont, fontSize: 20), textDirection: TextDirection.ltr),
      Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.rtl, children: [Flexible(child: Text(fa, textAlign: TextAlign.center, style: TextStyle(color: CN.text.withValues(alpha: 0.6)))), FaSpeakButton(fa, size: 26)]),
    ]),
  );
}

/// Text field + mic for one side of the conversation. The mic uses the phone's own speech recognition
/// (text only goes to the server); recording audio for Gemini happens only with the optional fallback ON and
/// no recognizer for the language. Without both, a short Persian hint explains how to add the offline pack.
class _InputBar extends StatefulWidget {
  const _InputBar({
    required this.lang,
    required this.onText,
    required this.onAudio,
    required this.busy,
    required this.speech,
    required this.geminiFallback,
    this.compact = false,
  });
  final String lang; // fa | en | ja
  final void Function(String text, String stt) onText;
  final void Function(String b64) onAudio;
  final bool busy;
  final SpeechInput speech;
  final bool geminiFallback;
  final bool compact;
  @override
  State<_InputBar> createState() => _InputBarState();
}

class _InputBarState extends State<_InputBar> {
  final _c = TextEditingController();
  AudioRecorder? _rec;
  bool _recording = false; // Gemini fallback recording
  bool _listening = false; // phone speech recognition
  DateTime? _started;

  @override
  void dispose() {
    _c.dispose();
    _rec?.dispose();
    super.dispose();
  }

  Future<void> _mic() async {
    if (_recording) return _recordForGemini();
    if (_listening) {
      await widget.speech.stop();
      return;
    }
    final supported = await widget.speech.supports(widget.lang);
    if (!supported) {
      if (widget.geminiFallback) return _recordForGemini();
      return _showHint();
    }
    setState(() => _listening = true);
    final r = await widget.speech.listen(widget.lang, onPartial: (t) {
      if (mounted) _c.text = t;
    });
    if (!mounted) return;
    setState(() => _listening = false);
    switch (r.outcome) {
      case SttOutcome.text:
        final t = r.text.trim();
        if (t.isEmpty) return;
        _c.clear();
        widget.onText(t, 'device');
      case SttOutcome.unavailable:
        if (widget.geminiFallback) return _recordForGemini();
        _showHint();
      case SttOutcome.noPermission:
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اجازه‌ی میکروفون داده نشده است.')));
      case SttOutcome.error:
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تشخیص گفتار گوشی خطا داد (${r.error ?? ''}). دوباره بگویید یا بنویسید.')));
      case SttOutcome.cancelled:
        break;
    }
  }

  void _showHint() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تشخیص گفتار در دسترس نیست'),
        content: Text(sttInstallHintFa(widget.lang), key: const Key('stt-hint')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('باشه'))],
      ),
    );
  }

  /// Optional fallback (setting OFF by default): record and let Gemini transcribe.
  Future<void> _recordForGemini() async {
    final rec = _rec ??= AudioRecorder();
    if (_recording) {
      final path = await rec.stop();
      setState(() => _recording = false);
      if (path == null) return;
      final bytes = await File(path).readAsBytes();
      if (bytes.length < 8000) return; // too short
      widget.onAudio(base64Encode(bytes));
      return;
    }
    if (!await rec.hasPermission()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اجازه‌ی میکروفون داده نشده است.')));
      return;
    }
    final path = p.join((await getTemporaryDirectory()).path, 'cn_mic_${widget.lang}.wav');
    await rec.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: path);
    _started = DateTime.now();
    setState(() => _recording = true);
    // hard cap: 45 s (the server accepts about a minute of 16 kHz WAV)
    Future.delayed(const Duration(seconds: 45), () {
      if (_recording && _started != null && DateTime.now().difference(_started!).inSeconds >= 44) _recordForGemini();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ja = widget.lang == 'ja';
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 6, 10, widget.compact ? 6 : 10),
      child: Row(children: [
        if (ja) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Text('🇯🇵', style: TextStyle(fontSize: 20))),
        Expanded(
          child: Directionality(
            textDirection: ja || widget.lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
            child: TextField(
              controller: _c,
              enabled: !widget.busy,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.send,
              style: TextStyle(fontFamily: ja ? CN.jaFont : CN.faFont),
              decoration: InputDecoration(
                isDense: true,
                hintText: ja ? '日本語で入力…' : (widget.lang == 'en' ? 'Type in English…' : 'به فارسی بنویسید…'),
              ),
              onSubmitted: (v) {
                if (v.trim().isEmpty) return;
                widget.onText(v.trim(), 'typed');
                _c.clear();
              },
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          key: Key('mic-${widget.lang}'),
          style: IconButton.styleFrom(backgroundColor: _recording || _listening ? CN.primary : CN.audio, foregroundColor: _recording || _listening ? CN.onPrimary : CN.onAudio, minimumSize: const Size(48, 48)),
          tooltip: _recording || _listening ? 'پایان' : 'گفتن',
          onPressed: widget.busy ? null : _mic,
          icon: Icon(_recording || _listening ? Icons.stop_rounded : Icons.mic_rounded),
        ),
        const SizedBox(width: 4),
        IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: CN.primary, minimumSize: const Size(48, 48)),
          tooltip: 'ترجمه',
          onPressed: widget.busy
              ? null
              : () {
                  final v = _c.text.trim();
                  if (v.isEmpty) return;
                  widget.onText(v, 'typed');
                  _c.clear();
                },
          icon: const Icon(Icons.send_rounded),
        ),
      ]),
    );
  }
}
