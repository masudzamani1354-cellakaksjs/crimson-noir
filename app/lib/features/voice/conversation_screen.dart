// «مکالمه» — talk with a Japanese person: type or speak on both sides. Persian (or English) ⇄ Japanese.
// Two layouts: chat (default) and face-to-face split screen. Turning the Japanese speaker's half upside down (180°,
// for someone sitting opposite) is a separate toggle, OFF by default (feedback 2026-12-25); both choices are kept.
// New messages slide in from their side, the face-to-face halves cross-fade, the chat follows the newest message and a
// «در حال ترجمه…» bubble shows while waiting; all of it is plain under reduced motion (MediaQuery.disableAnimations).
//
// No limits (2026-12-27): every session and turn is stored on the phone (conversation_store.dart) and survives a
// restart; the chat is a lazily built list over a bounded window of turns (older pages load on scroll), so thousands of
// turns cost no more memory than a few hundred. The model keeps the whole conversation in mind through a rolling
// summary it updates every few turns plus the last turns verbatim (conversation_logic.dart). Long text and long
// recordings are split at sentence ends / quiet moments and sent one piece after another into the same message.
// Identical requests are answered from the phone's cache. When every online model is out of today's free quota a
// Persian notice says when it comes back and what still works offline. Japanese is spoken only with free engines
// (Edge / on-device VOICEVOX / clips / the phone's voice) — never the Gemini TTS fallback.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../audio/media_controls.dart';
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
import '../dictionary/dictionary_screen.dart';
import 'conversation_logic.dart';
import 'conversation_store.dart';
import '../../core/mode/app_side.dart';
import 'conversation_words.dart';
import '../../core/widgets/ruby_label.dart';
import '../study/dna_sheet.dart' show DnaButton;

/// One message of the conversation (kept for older callers; the screen works on [ConvTurn]).
typedef Turn = ConvTurn;

/// One piece of a long input: a text piece, or a range of a recording.
class _Piece {
  _Piece.text(this.text) : wav = null, info = null, range = null;
  _Piece.audio(Uint8List this.wav, WavInfo this.info, (int, int) this.range) : text = null;
  final String? text;
  final Uint8List? wav;
  final WavInfo? info;
  final (int, int)? range;
}

class _Retry {
  _Retry(this.mine, this.stt, this.pieces);
  final bool mine;
  final String stt;
  final List<_Piece> pieces;
}

class _Notice {
  _Notice(this.text, {this.offline = false, this.query});
  final String text;
  final bool offline; // quota or no connection: offer the offline pieces
  final String? query;
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, this.api, this.speech, this.geminiFallback, this.store});
  final VoiceApi? api;

  /// The phone's speech recognizer (tests pass a fake).
  final SpeechInput? speech;

  /// Overrides VoicePrefs.sttGeminiFallback (tests).
  final bool? geminiFallback;

  /// Where sessions are kept (tests pass one); default: the app database, else memory.
  final ConversationStore? store;
  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  bool _split = false;
  bool _flip = false; // the Japanese half upside down (face-to-face only); off by default
  bool _english = false;
  bool _autoSpeak = true;
  bool _busy = false;
  bool? _pendingMine; // which side is waiting for /v1/converse
  String? _progress; // «بخش ۲ از ۵» while a long input is sent piece by piece
  _Notice? _notice;
  _Retry? _retry;
  /// The chat list's controller. A layout switch cross-fades the old layout out while the new one comes in; switching
  /// back within that fade put two chat lists on one controller ("ScrollController attached to multiple scroll
  /// views", QA sweep 12-31), so every layout gets its own and the old ones are disposed with the screen.
  ScrollController _scroll = ScrollController();
  final _oldScrolls = <ScrollController>[];

  void _freshScroll() {
    _oldScrolls.add(_scroll);
    _scroll = ScrollController();
  }

  ConversationStore? _store;
  ConvSession? _session;
  TurnWindow? _win;

  static const _kSplit = 'conv.split', _kFlip = 'conv.flip', _kSession = 'conv.session';

  /// Text pieces per request; the server makes one model call per ≤ 1200 characters.
  static const pieceChars = 1000;

  /// Audio pieces per request (≈ 1.6 MB of 16 kHz WAV, under the server's ≈ 60 s per-request cap).
  static const pieceSeconds = 50.0;

  /// Internal safety cap of one recording (memory); the user is told and can simply record again.
  static const maxRecording = Duration(minutes: 20);

  static SqliteConversationStore? _sqlite;

  List<ConvTurn> get _turns => _win?.items ?? const [];

  @override
  void initState() {
    super.initState();
    VoiceService.freeOnlyScope++;
    _restore();
    // the reply is spoken as soon as it arrives: have the engine and the chosen voice ready before that
    unawaited(VoiceService.maybe?.warmUp());
  }

  Future<ConversationStore> _openStore() async {
    if (widget.store != null) return widget.store!;
    if (AppServices.isReady) {
      try {
        return _sqlite ??= await SqliteConversationStore.open(AppServices.I.db.db);
      } catch (e) {
        debugPrint('conversation store: $e');
      }
    }
    return MemoryConversationStore();
  }

  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _split = p.getBool(_kSplit) ?? false;
        _flip = p.getBool(_kFlip) ?? false;
      });
      final store = _store = await _openStore();
      final id = p.getInt(_kSession);
      final s = id == null ? null : await store.session(id);
      if (s != null) await _open(s);
    } catch (e) {
      debugPrint('conversation restore: $e');
      _store ??= MemoryConversationStore();
    }
  }

  /// Shows [s] (its latest page) and remembers it as the session to resume.
  Future<void> _open(ConvSession s) async {
    final w = TurnWindow(_store!, s.id);
    await w.openLatest();
    if (!mounted) return;
    setState(() {
      _session = s;
      _win = w;
      _notice = null;
      _retry = null;
    });
    _toBottom();
    // remembered for the next start; never awaited (a sending message must not wait on preferences)
    unawaited(SharedPreferences.getInstance().then((p) => p.setInt(_kSession, s.id)).then((_) {}, onError: (Object _) {}));
  }

  Future<ConvSession> _ensureSession(String firstText) async {
    final store = _store ??= await _openStore();
    if (_session != null) return (await store.session(_session!.id)) ?? _session!;
    final s = await store.createSession(title: sessionTitleFrom(firstText));
    await _open(s);
    return s;
  }

  Future<void> _newSession() async {
    if (_busy) return;
    final store = _store ??= await _openStore();
    await _open(await store.createSession());
  }

  Future<void> _clearSession() async {
    final s = _session;
    if (s == null || _busy) return;
    await _store!.clearSession(s.id);
    _win?.clear();
    if (mounted) setState(() => _notice = null);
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
    VoiceService.freeOnlyScope--;
    VoiceQueue.I.clear(this);
    _scroll.dispose();
    for (final c in _oldScrolls) {
      c.dispose();
    }
    super.dispose();
  }

  /// The mini-player's «next sentence»: the loaded turns' Japanese lines, oldest first (updated after a frame
  /// whenever the loaded turns change, never during build).
  String _queued = '';
  void _syncQueue(List<ConvTurn> turns) {
    final ja = [for (final t in turns) if (t.ja.trim().isNotEmpty) t.ja];
    final sig = '${ja.length}:${ja.isEmpty ? '' : ja.last}';
    if (sig == _queued) return;
    _queued = sig;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      VoiceQueue.I.set(this, ja, [for (final j in ja) () => SpeakRequest(j)]);
    });
  }

  /// Follows the newest message in the chat (the list is reversed: the newest is at offset 0).
  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _scroll.offset == 0) return;
      if (CN.reduceMotion(context)) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
      }
    });
  }

  VoiceApi? get _api => widget.api ?? (AppServices.isReady && AppServices.I.api is VoiceApi ? AppServices.I.api as VoiceApi : null);

  SpeechInput get _speech => widget.speech ?? defaultSpeechInput;
  bool get _geminiFallback => widget.geminiFallback ?? VoiceService.maybe?.prefs.sttGeminiFallback ?? false;

  void _sendText(bool mine, String text, String stt) => _send(mine: mine, stt: stt, pieces: [for (final t in splitForConverse(text, max: pieceChars)) _Piece.text(t)]);

  void _sendAudio(bool mine, Uint8List wav) {
    final info = parseWav(wav);
    if (info == null) {
      setState(() => _notice = _Notice(tr('فایل صدای ضبط‌شده خوانده نشد. دوباره بگویید یا بنویسید.', '録音したファイルを読めませんでした。もう一度話すか、文字で書いてください。')));
      return;
    }
    _send(mine: mine, stt: 'gemini', pieces: [for (final r in wavSegments(wav, info, maxSeconds: pieceSeconds)) _Piece.audio(wav, info, r)]);
  }

  /// Identical request → the phone's cache (no network, no quota). On quota / no connection, the earlier
  /// translation of the very same words (any context) is used, with a note.
  Future<Map<String, dynamic>> _converseCached(VoiceApi api, Map<String, dynamic> body) async {
    final store = _store!;
    final key = converseCacheKey(body);
    final text = body['text'] as String?;
    final loose = text == null ? null : converseLooseKey(body['from'] as String, body['to'] as String, text);
    final hit = await store.cacheGet(key);
    if (hit != null) return {...hit, 'cached_local': true};
    try {
      final j = await api.converse(body);
      unawaited(store.cachePut(key, j).catchError((_) {}));
      if (loose != null) unawaited(store.cachePut(loose, {...j}..remove('summary')).catchError((_) {}));
      return j;
    } on ApiException catch (e) {
      const offlineKinds = {ApiErrorKind.quotaExhausted, ApiErrorKind.offline, ApiErrorKind.serverUnreachable, ApiErrorKind.timeout};
      if (loose != null && offlineKinds.contains(e.kind)) {
        final old = await store.cacheGet(loose);
        if (old != null) {
          return {
            ...old,
            'cached_local': true,
            'warnings_fa': [...((old['warnings_fa'] as List?) ?? const []), trp('ترجمه‌ی آنلاین الان در دسترس نیست؛ ترجمه‌ی قبلیِ همین جمله از حافظه‌ی گوشی آمد.', '今はオンラインの翻訳《ほんやく》が使えません。この文の前の訳を端末《たんまつ》の記録から出しました。')],
          };
        }
      }
      rethrow;
    }
  }

  /// Sends [pieces] (one long input) one after another into ONE message, each with the conversation memory.
  Future<void> _send({required bool mine, required List<_Piece> pieces, String stt = 'typed'}) async {
    final api = _api;
    if (_busy || pieces.isEmpty) return;
    if (api == null) {
      // was a silent no-op (a dead send button) when the server is not set up
      setState(() => _notice = _Notice(tr('سرور تنظیم نشده یا سرویس مکالمه در دسترس نیست. آدرس سرور را در «تنظیمات» وارد کنید.', 'サーバーが設定されていないか、会話が使えません。「設定」でサーバーのアドレスを入れてください。')));
      return;
    }
    setState(() {
      _busy = true;
      _pendingMine = mine;
      _notice = null;
      _retry = null;
      _progress = pieces.length > 1 ? faDigits(tr('بخش ۱ از ${pieces.length}', '${pieces.length} 部分の 1')) : null;
    });
    _toBottom();
    final from = mine ? _myLang : _theirLang;
    final to = mine ? _theirLang : _myLang;
    if (stt != 'typed') unawaited(VoiceService.maybe?.prefs.count(stt == 'gemini' ? 'stt_gemini' : 'stt_device'));
    final parts = <Map<String, dynamic>>[];
    ConvTurn? turn;
    var i = 0;
    try {
      final firstText = pieces.first.text ?? '🎤';
      var session = await _ensureSession(firstText);
      for (; i < pieces.length; i++) {
        final piece = pieces[i];
        if (pieces.length > 1 && mounted) setState(() => _progress = faDigits(tr('بخش ${i + 1} از ${pieces.length}', '${pieces.length} 部分の ${i + 1}')));
        final ctx = await buildConvContext(_store!, session);
        final body = <String, dynamic>{
          'from': from,
          'to': to,
          // fast call: translation only (variants are fetched when «حالت‌های دیگه» is tapped)
          'want_variants': false,
          ...ctx.toBody(),
          if (piece.text != null) 'text': piece.text,
          if (piece.wav != null) 'audio': {'mime': 'audio/wav', 'data': base64Encode(wavSlice(piece.wav!, piece.info!, piece.range!))},
          'stt': piece.wav != null ? 'gemini' : stt,
        };
        final j = await _converseCached(api, body);
        final summary = (j['summary'] as String?)?.trim() ?? '';
        if (summary.isNotEmpty && ctx.foldUpto != null) {
          await _store!.setSummary(session.id, summary, ctx.foldUpto!);
        }
        parts.add(j..remove('summary'));
        final merged = mergeConverseParts(parts);
        if (turn == null) {
          turn = await _store!.addTurn(session.id, mine: mine, data: merged);
          await _win!.append(turn);
          if (_session != null && _session!.title.isEmpty) {
            await _store!.renameSession(session.id, sessionTitleFrom(turn.transcript));
          }
        } else {
          turn.data = merged;
          await _store!.updateTurn(turn);
          _win!.replace(turn);
        }
        session = (await _store!.session(session.id)) ?? session;
        _session = session;
        if (!mounted) return;
        setState(() {});
        _toBottom();
      }
      if (_autoSpeak && mine && turn != null && turn.ja.isNotEmpty) {
        unawaited(VoiceService.maybe?.speak(SpeakRequest(turn.ja, freeOnly: true)));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      final rest = pieces.sublist(i);
      final quota = e.kind == ApiErrorKind.quotaExhausted;
      final offline = quota || e.kind == ApiErrorKind.offline || e.kind == ApiErrorKind.serverUnreachable;
      final head = parts.isEmpty ? '' : faDigits(tr('${parts.length} بخش از ${pieces.length} ترجمه شد؛ بقیه فرستاده نشد. ', '${pieces.length} 部分のうち ${parts.length} 部分を訳しました。残りは送っていません。'));
      final msg = quota ? quotaNoticeFa(e.resetAt ?? nextPacificMidnight()) : '${e.kind.titleFa}: ${e.messageFa ?? e.kind.reasonFa}';
      final q = pieces.first.text?.trim();
      setState(() {
        _retry = _Retry(mine, stt, rest);
        _notice = _Notice('$head$msg', offline: offline, query: q == null || q.isEmpty ? null : (q.length > 40 ? q.substring(0, 40) : q));
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _retry = _Retry(mine, stt, pieces.sublist(i));
          _notice = _Notice(tr('خطا: $e', 'エラー：$e'));
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingMine = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _showSessions() async {
    final store = _store ??= await _openStore();
    final list = await store.sessions();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: CN.bg,
      builder: (ctx) => _SessionsSheet(
        sessions: list,
        current: _session?.id,
        onOpen: (s) {
          Navigator.pop(ctx);
          _open(s);
        },
        onDelete: (s) async {
          await store.deleteSession(s.id);
          if (_session?.id == s.id && mounted) {
            setState(() {
              _session = null;
              _win = null;
            });
          }
        },
        onNew: () {
          Navigator.pop(ctx);
          _newSession();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('مکالمه', '会話')),
        actions: [
          const VoiceMenuButton(),
          IconButton(
            key: const Key('conv-layout'),
            tooltip: _split ? tr('حالت چت', 'チャット') : tr('حالت روبه‌رو', '向かい合わせ'),
            icon: Icon(_split ? Icons.chat_rounded : Icons.splitscreen_rounded),
            onPressed: () {
              setState(() {
                _split = !_split;
                _freshScroll();
              });
              _save();
            },
          ),
          PopupMenuButton<String>(
            key: const Key('conv-menu'),
            onSelected: (v) {
              setState(() {
                if (v == 'flip') {
                  _flip = !_flip;
                  _freshScroll();
                }
                if (v == 'en') _english = !_english;
                if (v == 'auto') _autoSpeak = !_autoSpeak;
              });
              if (v == 'flip') _save();
              if (v == 'clear') _clearSession();
              if (v == 'new') _newSession();
              if (v == 'sessions') _showSessions();
            },
            itemBuilder: (_) => [
              PopupMenuItem(key: Key('conv-new'), value: 'new', child: Text(tr('گفتگوی تازه', '新しい会話'))),
              PopupMenuItem(key: Key('conv-sessions'), value: 'sessions', child: Text(tr('گفتگوهای ذخیره‌شده…', '保存した会話…'))),
              CheckedPopupMenuItem(key: const Key('conv-flip'), value: 'flip', checked: _flip, child: Text(tr('نیمه‌ی ژاپنی وارونه (روبه‌رو)', 'ペルシア語の側をさかさまに（向かい合わせ）'))),
              CheckedPopupMenuItem(value: 'en', checked: _english, child: Text(tr('زبان من: انگلیسی', 'わたしの言葉：英語'))),
              CheckedPopupMenuItem(value: 'auto', checked: _autoSpeak, child: Text(tr('پخش خودکار ژاپنی', 'ペルシア語を自動で読む'))),
              PopupMenuItem(key: Key('conv-clear'), value: 'clear', child: Text(tr('پاک کردن این گفتگو', 'この会話を消す'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          if (_notice != null) _noticeView(_notice!),
          if (_busy) LinearProgressIndicator(minHeight: 2, color: CN.audio),
          if (_progress != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_progress!, key: const Key('conv-progress'), style: TextStyle(fontSize: 12, color: CN.textDim))),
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

  Widget _noticeView(_Notice n) => Padding(
    key: const Key('conv-notice'),
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WarnNote(text: n.text),
      Wrap(spacing: 6, children: [
        if (_retry != null && _retry!.pieces.isNotEmpty)
          TextButton.icon(
            key: const Key('conv-retry'),
            onPressed: _busy ? null : () => _send(mine: _retry!.mine, stt: _retry!.stt, pieces: _retry!.pieces),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(tr('ارسال دوباره', 'もう一度送る')),
          ),
        if (n.offline && n.query != null)
          TextButton.icon(
            key: const Key('conv-offline-dict'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DictionaryScreen(initialQuery: n.query))),
            icon: const Icon(Icons.menu_book_rounded),
            label: Text(tr('واژه‌نامه‌ی آفلاین', 'オフライン辞書')),
          ),
        TextButton(onPressed: () => setState(() => _notice = null), child: Text(tr('بستن', '閉じる'))),
      ]),
    ]),
  );

  /// «کشوهای جدا»: on the Japanese-speaker side «me» speaks Japanese and the other person Persian.
  String get _myLang => isJaSide ? 'ja' : (_english ? 'en' : 'fa');
  String get _theirLang => isJaSide ? 'fa' : 'ja';

  void _sendMine(String t, String stt) => _sendText(true, t, stt);
  void _sendThem(String t, String stt) => _sendText(false, t, stt);

  Widget _splitView() {
    final last = _turns.isEmpty ? null : _turns.last;
    return Column(children: [
      // The other person's half (the Japanese speaker on the Persian side, the Persian speaker on the Japanese side);
      // upside down (facing someone opposite) only when that toggle is on. It shows MY last message in THEIR language.
      Expanded(
        child: RotatedBox(
          key: Key(isJaSide ? 'fa-half' : 'ja-half'),
          quarterTurns: _flip ? 2 : 0,
          child: Container(
            color: CN.surface.withValues(alpha: 0.6),
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.all(14), children: [
                  _swap(last != null && last.mine
                      ? KeyedSubtree(key: ObjectKey(last), child: isJaSide ? _bigFa(last) : _bigJa(last))
                      : isJaSide
                          // the Persian speaker reads this half: the hint is in Persian (with one Japanese line for me)
                          ? const _Hint(key: ValueKey('hint-fa'), ja: 'ペルシア語を話す人の側です', fa: 'به فارسی بنویسید یا میکروفون را بزنید؛ ترجمه‌ی ژاپنی برای طرف مقابل نشان داده می‌شود.')
                          : const _Hint(key: ValueKey('hint-ja'), ja: '日本語で話してください。', fa: 'طرف ژاپنی: اینجا بنویسید یا میکروفون را بزنید')),
                  if (_busy && _pendingMine == false) const _Thinking(mine: false),
                ]),
              ),
              _InputBar(lang: _theirLang, busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: _sendThem, onAudio: (b) => _sendAudio(false, b)),
            ]),
          ),
        ),
      ),
      Container(height: 2, color: CN.primary.withValues(alpha: 0.6)),
      Expanded(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(14), children: [
              _swap(last != null
                  ? KeyedSubtree(key: ObjectKey(last), child: _turnCard(last))
                  : isJaSide
                      ? const _Hint(key: ValueKey('hint-me'), ja: '日本語で書くか話してください。ペルシア語の訳が相手の側に出て、読み上げられます。', fa: '')
                      : const _Hint(key: ValueKey('hint-me'), ja: '', fa: 'به فارسی بنویسید یا بگویید؛ ترجمه‌ی ژاپنی برای طرف مقابل نشان داده و خوانده می‌شود.')),
              if (_busy && _pendingMine == true) const _Thinking(mine: true),
            ]),
          ),
          _InputBar(lang: _myLang, busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: _sendMine, onAudio: (b) => _sendAudio(true, b)),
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

  /// Japanese side, face-to-face: my message as big Persian for the Persian speaker opposite, with its voice.
  Widget _bigFa(ConvTurn t) => Column(key: const Key('big-fa'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text(t.fa, textDirection: TextDirection.rtl, textAlign: TextAlign.start, style: const TextStyle(fontSize: 24, height: 1.7)),
    if (t.fa.isNotEmpty) Align(alignment: AlignmentDirectional.centerEnd, child: FaSpeakButton(t.fa, size: 30)),
  ]);

  Widget _bigJa(ConvTurn t) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    KaraokeBlock(japanese: t.ja, jaSize: 24, romajiSize: 15, segmentsJa: [for (final s in t.segments) s['ja'] as String? ?? ''], segmentsFa: const []),
  ]);

  /// Near the oldest loaded turn → the next older page; back near the newest while scrolled back → newer pages.
  bool _onScroll(ScrollNotification n) {
    final w = _win;
    if (w == null || n.metrics.axis != Axis.vertical) return false;
    if (n.metrics.extentAfter < 800 && w.hasOlder) {
      w.loadOlder().then((added) {
        if (added > 0 && mounted) setState(() {});
      });
    } else if (n.metrics.extentBefore < 300 && w.hasNewer) {
      w.loadNewer().then((added) {
        if (added > 0 && mounted) setState(() {});
      });
    }
    return false;
  }

  static const _honest = 'تعداد پیام‌ها و طول گفتگو محدودیتی ندارد و گفتگو روی همین گوشی ذخیره می‌شود. '
      'ترجمه آنلاین است و به سهمیه‌ی رایگان روزانه‌ی مدل‌های گوگل بستگی دارد (نامحدود نیست)؛ جمله‌ی تکراری از حافظه‌ی گوشی جواب داده می‌شود.';

  Widget _chatView() {
    final turns = _turns;
    _syncQueue(turns);
    final w = _win;
    final thinking = _busy && _pendingMine != null;
    final empty = turns.isEmpty && !(w?.hasOlder ?? false);
    // reversed list: index 0 is the newest (the «در حال ترجمه…» bubble when waiting); built lazily
    final count = (thinking ? 1 : 0) + (empty ? 1 : turns.length) + ((w?.hasOlder ?? false) ? 1 : 0);
    return Column(children: [
      Expanded(
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ListView.builder(
            key: const Key('conv-list'),
            controller: _scroll,
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: count,
            itemBuilder: (context, i) {
              if (thinking) {
                if (i == 0) return Align(alignment: _pendingMine! ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd, child: _Thinking(mine: _pendingMine!));
                i--;
              }
              if (empty) {
                return isJaSide
                      ? const _Hint(ja: '日本語で書くか話してください。相手のペルシア語は下の「ペルシア語で書いてください」の欄に入れます。言葉をタップすると辞書が開きます。', fa: '')
                      : const _Hint(ja: '', fa: 'جمله‌ی خود را به فارسی بنویسید یا بگویید. جمله‌ی طرف ژاپنی را در کادر پایینِ «日本語で入力…» بنویسید یا بگویید. روی هر واژه‌ی ژاپنی بزنید تا معنی‌اش بیاید.\n$_honest');
              }
              if (i >= turns.length) {
                return Padding(
                  key: const Key('conv-older'),
                  padding: const EdgeInsets.all(10),
                  child: Text(tr('پیام‌های قدیمی‌تر…', '前のメッセージ…'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: CN.textDim)),
                );
              }
              final t = turns[turns.length - 1 - i];
              return Align(
                key: ValueKey('turn-${t.id}'),
                alignment: t.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _MessageIn(mine: t.mine, child: _turnCard(t))),
              );
            },
          ),
        ),
      ),
      _InputBar(lang: _myLang, busy: _busy, speech: _speech, geminiFallback: _geminiFallback, onText: _sendMine, onAudio: (b) => _sendAudio(true, b)),
      _InputBar(lang: _theirLang, busy: _busy, compact: true, speech: _speech, geminiFallback: _geminiFallback, onText: _sendThem, onAudio: (b) => _sendAudio(false, b)),
    ]);
  }

  Widget _turnCard(ConvTurn t) {
    final segJa = [for (final s in t.segments) s['ja'] as String? ?? ''];
    final segFa = [for (final s in t.segments) s['fa'] as String? ?? ''];
    return Container(
      key: Key('turn-card-${t.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: t.mine ? CN.primary.withValues(alpha: 0.12) : CN.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: (t.mine ? CN.primary : CN.audio).withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.mine ? '${tr('شما گفتید', 'あなた')}: ${t.transcript}' : '${tr('طرف مقابل', '相手')}: ${t.transcript}', style: TextStyle(fontSize: 12, color: CN.text.withValues(alpha: 0.6))),
        const SizedBox(height: 6),
        KaraokeBlock(japanese: t.ja, persian: t.fa, segmentsJa: segJa, segmentsFa: segFa, trailing: DnaButton(isJaSide ? t.fa : t.ja, key: Key('conv-dna-${t.id}'))),
        // dictionary inside the conversation: the words this side learns are tappable (conversation_words.dart)
        if (isJaSide)
          ConvWordStrip(key: Key('conv-words-${t.id}'), text: t.fa, lang: 'fa')
        else
          ConvWordStrip(key: Key('conv-words-${t.id}'), text: t.ja, lang: 'ja'),
        if (t.fa.isNotEmpty) Align(alignment: AlignmentDirectional.centerStart, child: FaSpeakButton(t.fa, size: 26)),
        if (_english && t.en.isNotEmpty) Text(t.en, style: TextStyle(fontSize: 12.5, color: CN.text.withValues(alpha: 0.6)), textDirection: TextDirection.ltr),
        for (final n in ((t.data['notes_fa'] as List?) ?? const [])) GoldNote(text: n as String),
        for (final w in ((t.data['warnings_fa'] as List?) ?? const [])) Text(w as String, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: Key('variants-${_turns.indexOf(t)}'),
            onPressed: _variantsLoading.contains(t.id) ? null : () => _openVariants(t),
            icon: _variantsLoading.contains(t.id)
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: CN.audio))
                : Icon(Icons.theater_comedy_rounded, color: CN.audio),
            label: Text(t.variants.isEmpty ? tr('حالت‌های دیگه', 'ほかの言い方') : tr('حالت‌های دیگه (${t.variants.length})', 'ほかの言い方（${t.variants.length}）')),
          ),
        ),
      ]),
    );
  }

  final Set<int> _variantsLoading = {};

  /// Variants are a second, on-demand call (the main call stays small and fast). For a long message they are made
  /// for its first piece (the server makes variants per ≤ 1200 characters).
  Future<void> _openVariants(ConvTurn t) async {
    if (t.variants.isNotEmpty) return _showVariants(t);
    final api = _api;
    if (api == null || _store == null) return;
    setState(() => _variantsLoading.add(t.id));
    try {
      final pieces = splitForConverse(t.transcript, max: pieceChars);
      final j = await _converseCached(api, {
        'from': t.mine ? _myLang : _theirLang,
        'to': t.mine ? _theirLang : _myLang,
        'want_variants': true,
        'text': pieces.isEmpty ? t.transcript : pieces.first,
        'stt': 'typed',
        'context': const [],
      });
      t.data['variants'] = j['variants'];
      await _store!.updateTurn(t);
      if (mounted) _showVariants(t);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _notice = _Notice(
          e.kind == ApiErrorKind.quotaExhausted ? quotaNoticeFa(e.resetAt ?? nextPacificMidnight()) : '${e.kind.titleFa}: ${e.messageFa ?? ''}',
          offline: e.kind == ApiErrorKind.quotaExhausted || e.kind == ApiErrorKind.offline,
          query: t.transcript.length > 40 ? t.transcript.substring(0, 40) : t.transcript,
        ));
      }
    } catch (e) {
      if (mounted) setState(() => _notice = _Notice(tr('خطا: $e', 'エラー：$e')));
    } finally {
      if (mounted) setState(() => _variantsLoading.remove(t.id));
    }
  }

  void _showVariants(ConvTurn t) {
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
            Text(tr('همین جمله با لحن‌های دیگر', '同じ文をほかの言い方で'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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

/// Saved conversations: open one, delete one, or start a new one.
class _SessionsSheet extends StatefulWidget {
  const _SessionsSheet({required this.sessions, required this.current, required this.onOpen, required this.onDelete, required this.onNew});
  final List<ConvSession> sessions;
  final int? current;
  final void Function(ConvSession) onOpen;
  final Future<void> Function(ConvSession) onDelete;
  final VoidCallback onNew;
  @override
  State<_SessionsSheet> createState() => _SessionsSheetState();
}

class _SessionsSheetState extends State<_SessionsSheet> {
  late final List<ConvSession> _list = [...widget.sessions];
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: 0.8,
    child: ListView.builder(
      key: const Key('conv-sessions-list'),
      padding: EdgeInsets.fromLTRB(12, 12, 12, sheetBottomInset(context)),
      itemCount: _list.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return ListTile(
            leading: Icon(Icons.add_comment_rounded, color: CN.audio),
            title: Text(tr('گفتگوی تازه', '新しい会話'), style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(_list.isEmpty ? tr('هنوز گفتگویی ذخیره نشده است.', '保存した会話はまだありません。') : tr('گفتگوها روی همین گوشی ذخیره می‌شوند.', '会話はこの端末に保存されます。')),
            onTap: widget.onNew,
          );
        }
        final s = _list[i - 1];
        final d = s.updatedAt.toLocal();
        return ListTile(
          key: Key('conv-session-${s.id}'),
          selected: s.id == widget.current,
          title: Text(s.title.isEmpty ? tr('گفتگوی بی‌نام', '名前のない会話') : s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(faDigits(tr('${s.turnCount} پیام · ${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}', '${s.turnCount} 件・${d.year}/${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'))),
          onTap: () => widget.onOpen(s),
          trailing: IconButton(
            tooltip: tr('حذف', '削除'),
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              await widget.onDelete(s);
              if (mounted) setState(() => _list.remove(s));
            },
          ),
        );
      },
    ),
  );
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
      Text(mine ? tr('در حال ترجمه…', '翻訳中…') : '翻訳中…', style: TextStyle(fontSize: 12.5, color: CN.textDim)),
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
      if (fa.isNotEmpty) Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.rtl, children: [Flexible(child: Text(fa, textAlign: TextAlign.center, style: TextStyle(color: CN.text.withValues(alpha: 0.6)))), FaSpeakButton(fa, size: 26)]),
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
  final void Function(Uint8List wav) onAudio;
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
  Timer? _capTimer;

  @override
  void dispose() {
    _capTimer?.cancel();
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('اجازه‌ی میکروفون داده نشده است.', 'マイクの許可がありません。'))));
      case SttOutcome.error:
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: RubyLabel(tr('تشخیص گفتار گوشی خطا داد (${r.error ?? ''}). دوباره بگویید یا بنویسید.', '端末《たんまつ》の音声認識がエラーになりました（${r.error ?? ''}）。もう一度話すか、文字で書いてください。'))));
      case SttOutcome.cancelled:
        break;
    }
  }

  void _showHint() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تشخیص گفتار در دسترس نیست', '音声認識が使えません')),
        content: Text(sttInstallHintFa(widget.lang), key: const Key('stt-hint')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('باشه', 'はい')))],
      ),
    );
  }

  /// Optional fallback (setting OFF by default): record and let Gemini transcribe. No length limit for the user: a
  /// long recording is split into ≈ 50 s pieces at quiet moments and sent one after another. Only a 20-minute safety
  /// cap per recording (memory) stops it, and sends what was recorded.
  Future<void> _recordForGemini() async {
    final rec = _rec ??= AudioRecorder();
    if (_recording) {
      _capTimer?.cancel();
      final path = await rec.stop();
      setState(() => _recording = false);
      if (path == null) return;
      final bytes = await File(path).readAsBytes();
      if (bytes.length < 8000) return; // too short
      widget.onAudio(bytes);
      return;
    }
    if (!await rec.hasPermission()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('اجازه‌ی میکروفون داده نشده است.', 'マイクの許可がありません。'))));
      return;
    }
    final path = p.join((await getTemporaryDirectory()).path, 'cn_mic_${widget.lang}.wav');
    await rec.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: path);
    setState(() => _recording = true);
    _capTimer?.cancel();
    _capTimer = Timer(_ConversationScreenState.maxRecording, () {
      if (!_recording || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('ضبط ۲۰ دقیقه‌ای فرستاده شد؛ برای ادامه دوباره میکروفون را بزنید.', '20分の録音を送りました。続けるには、もう一度マイクをタップしてください。'))));
      _recordForGemini();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ja = widget.lang == 'ja';
    final hint0 = ja ? '日本語で入力…' : (widget.lang == 'en' ? 'Type in English…' : tr('به فارسی بنویسید…', 'ペルシア語で書いてください…'));
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 6, 10, widget.compact ? 6 : 10),
      child: Row(children: [
        if (widget.lang == (isJaSide ? 'fa' : 'ja'))
          Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Container(
            // the other speaker's row: a language badge (flag emoji draw as boxes on Linux / Windows)
            key: const Key('conv-other-badge'),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(color: CN.audio.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.audio.withValues(alpha: 0.5))),
            child: Text(isJaSide ? 'فا' : '日', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: CN.audio, fontFamily: isJaSide ? CN.faFont : CN.jaFont)),
          )),
        Expanded(
          child: Directionality(
            textDirection: ja || widget.lang == 'en' ? TextDirection.ltr : TextDirection.rtl,
            child: TextField(
              controller: _c,
              enabled: !widget.busy,
              minLines: 1,
              maxLines: 5, // no length limit: long text is sent in pieces
              textInputAction: TextInputAction.send,
              style: TextStyle(fontFamily: ja ? CN.jaFont : CN.faFont),
              decoration: InputDecoration(
                isDense: true,
                hintText: hint0,
                // the hint is in the UI language (Japanese on the Japanese side) even when the field takes Persian
                hintTextDirection: textDirOf(hint0),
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
          tooltip: _recording || _listening ? tr('پایان', '終わり') : tr('گفتن', '話す'),
          onPressed: widget.busy ? null : _mic,
          icon: Icon(_recording || _listening ? Icons.stop_rounded : Icons.mic_rounded),
        ),
        const SizedBox(width: 4),
        IconButton.filled(
          style: IconButton.styleFrom(backgroundColor: CN.primary, minimumSize: const Size(48, 48)),
          tooltip: tr('ترجمه', '翻訳'),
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
