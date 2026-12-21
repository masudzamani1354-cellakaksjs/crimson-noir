// «مکالمه» — talk with a Japanese person: type or speak on both sides. Persian (or English) ⇄ Japanese.
// Two layouts: face-to-face split screen (the Japanese speaker's half is rotated 180°) and chat.
// One /v1/converse call gives the transcript, the faithful translation, alignment segments (karaoke) and ≥12
// variants («حالت‌های دیگه»). Japanese is spoken; Persian is shown only (never spoken).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../app/theme.dart';
import '../../audio/speech_input.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/services.dart';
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
  bool _split = true;
  bool _english = false;
  bool _autoSpeak = true;
  final List<Turn> _turns = [];
  bool _busy = false;
  String? _error;

  VoiceApi? get _api => widget.api ?? (AppServices.isReady && AppServices.I.api is VoiceApi ? AppServices.I.api as VoiceApi : null);

  SpeechInput get _speech => widget.speech ?? DeviceSpeechInput.I;
  bool get _geminiFallback => widget.geminiFallback ?? VoiceService.maybe?.prefs.sttGeminiFallback ?? false;

  /// [stt]: typed | device (the phone recognized the speech; text only) | gemini (audio fallback).
  Future<void> _send({required bool mine, String? text, String? audioB64, String stt = 'typed'}) async {
    final api = _api;
    if (api == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'from': mine ? (_english ? 'en' : 'fa') : 'ja',
        'to': mine ? 'ja' : (_english ? 'en' : 'fa'),
        'want_variants': true,
        'context': [for (final t in _turns.reversed.take(4).toList().reversed) {'who': t.mine ? 'me' : 'them', 'text': t.mine ? t.transcript : t.ja}],
        if (text != null) 'text': text,
        if (audioB64 != null && text == null) 'audio': {'mime': 'audio/wav', 'data': audioB64},
        'stt': audioB64 != null && text == null ? 'gemini' : stt,
      };
      if (stt != 'typed') unawaited(VoiceService.maybe?.prefs.count(audioB64 != null ? 'stt_gemini' : 'stt_device'));
      final j = await api.converse(body);
      final turn = Turn(mine: mine, data: j);
      setState(() => _turns.add(turn));
      if (_autoSpeak && mine && turn.ja.isNotEmpty) {
        unawaited(VoiceService.maybe?.speak(SpeakRequest(turn.ja)));
      }
    } on ApiException catch (e) {
      setState(() => _error = '${e.kind.titleFa}: ${e.messageFa ?? ''}');
    } catch (e) {
      setState(() => _error = 'خطا: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مکالمه'),
        actions: [
          IconButton(
            tooltip: _split ? 'حالت چت' : 'حالت روبه‌رو',
            icon: Icon(_split ? Icons.chat_rounded : Icons.splitscreen_rounded),
            onPressed: () => setState(() => _split = !_split),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => setState(() {
              if (v == 'en') _english = !_english;
              if (v == 'auto') _autoSpeak = !_autoSpeak;
              if (v == 'clear') _turns.clear();
            }),
            itemBuilder: (_) => [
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
          if (_busy) const LinearProgressIndicator(minHeight: 2, color: VoiceColors.turquoise),
          Expanded(child: _split ? _splitView() : _chatView()),
        ]),
      ),
    );
  }

  Widget _splitView() {
    final last = _turns.isEmpty ? null : _turns.last;
    return Column(children: [
      // The Japanese speaker's half, facing them (rotated 180°).
      Expanded(
        child: RotatedBox(
          quarterTurns: 2,
          child: Container(
            color: CN.graphite.withValues(alpha: 0.6),
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  if (last != null && last.mine) _bigJa(last) else const _Hint(ja: '日本語で話してください。', fa: 'طرف ژاپنی: اینجا بنویسید یا میکروفون را بزنید'),
                ]),
              ),
              _InputBar(lang: 'ja', busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: false, text: t, stt: stt), onAudio: (b) => _send(mine: false, audioB64: b)),
            ]),
          ),
        ),
      ),
      Container(height: 2, color: CN.crimson.withValues(alpha: 0.6)),
      Expanded(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(14), children: [
              if (last != null && !last.mine) _turnCard(last) else if (last != null) _turnCard(last) else const _Hint(ja: '', fa: 'به فارسی بنویسید یا بگویید؛ ترجمه‌ی ژاپنی برای طرف مقابل نشان داده و خوانده می‌شود.'),
            ]),
          ),
          _InputBar(lang: _english ? 'en' : 'fa', busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: (t, stt) => _send(mine: true, text: t, stt: stt), onAudio: (b) => _send(mine: true, audioB64: b)),
        ]),
      ),
    ]);
  }

  Widget _bigJa(Turn t) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    KaraokeBlock(japanese: t.ja, jaSize: 24, romajiSize: 15, segmentsJa: [for (final s in t.segments) s['ja'] as String? ?? ''], segmentsFa: const []),
  ]);

  Widget _chatView() => Column(children: [
    Expanded(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_turns.isEmpty) const _Hint(ja: '', fa: 'جمله‌ی خود را به فارسی بنویسید یا بگویید. برای جمله‌ی طرف ژاپنی، دکمه‌ی 🇯🇵 را بزنید.'),
          for (final t in _turns)
            Align(
              alignment: t.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _turnCard(t)),
            ),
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
        color: t.mine ? CN.crimson.withValues(alpha: 0.12) : CN.graphite,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: (t.mine ? CN.crimson : VoiceColors.turquoise).withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.mine ? 'شما گفتید: ${t.transcript}' : '相手: ${t.transcript}', style: TextStyle(fontSize: 12, color: CN.pearl.withValues(alpha: 0.6))),
        const SizedBox(height: 6),
        KaraokeBlock(japanese: t.ja, persian: t.fa, segmentsJa: segJa, segmentsFa: segFa),
        if (_english && t.en.isNotEmpty) Text(t.en, style: TextStyle(fontSize: 12.5, color: CN.pearl.withValues(alpha: 0.6)), textDirection: TextDirection.ltr),
        for (final n in ((t.data['notes_fa'] as List?) ?? const [])) GoldNote(text: n as String),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: t.variants.isEmpty ? null : () => _showVariants(t),
            icon: const Icon(Icons.theater_comedy_rounded, color: VoiceColors.turquoise),
            label: Text('حالت‌های دیگه (${t.variants.length})'),
          ),
        ),
      ]),
    );
  }

  void _showVariants(Turn t) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: CN.obsidian,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.9,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, sheetBottomInset(ctx)),
          children: [
            const Text('همین جمله با لحن‌های دیگر', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const AudioControls(compact: true),
            const SizedBox(height: 8),
            for (final v in t.variants)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
                decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(v['label_fa'] as String? ?? v['style'] as String, style: const TextStyle(color: CN.gold, fontWeight: FontWeight.w800)),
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

class _Hint extends StatelessWidget {
  const _Hint({required this.ja, required this.fa});
  final String ja, fa;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(children: [
      if (ja.isNotEmpty) Text(ja, style: const TextStyle(fontFamily: CN.jaFont, fontSize: 20), textDirection: TextDirection.ltr),
      Text(fa, textAlign: TextAlign.center, style: TextStyle(color: CN.pearl.withValues(alpha: 0.6))),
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
          style: IconButton.styleFrom(backgroundColor: _recording || _listening ? CN.crimson : VoiceColors.turquoise, foregroundColor: CN.obsidian, minimumSize: const Size(48, 48)),
          tooltip: _recording || _listening ? 'پایان' : 'گفتن',
          onPressed: widget.busy ? null : _mic,
          icon: Icon(_recording || _listening ? Icons.stop_rounded : Icons.mic_rounded),
        ),
        const SizedBox(width: 4),
        IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: CN.crimson, minimumSize: const Size(48, 48)),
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
