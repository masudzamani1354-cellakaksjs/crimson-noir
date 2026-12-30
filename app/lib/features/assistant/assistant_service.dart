// Talks to POST /v1/assistant and keeps one chat per side (see assistant_logic.dart), saved between launches in
// SharedPreferences (ai.chat.fa / ai.chat.ja, last AiSession.maxSaved messages + the rolling summary). «پاک کردن
// تاریخچه» / 「履歴を消す」 empties it on disk too.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/mode/app_side.dart';
import '../../core/off_main.dart';
import '../../core/services.dart';
import '../dictionary/dict_db.dart';
import 'assistant_logic.dart';
import 'assistant_memory.dart';

class AssistantService {
  AssistantService._();
  static final AssistantService I = AssistantService._();

  /// Tests and screenshots: a fake API (never the network).
  AssistantApi? apiOverride;

  /// Tests: the dictionary used for the reading check.
  ReadingLookup? lookupOverride;

  /// Tests: whether the device is online.
  bool Function()? onlineOverride;

  /// «حافظه» / 「メモリー」: the user's notes, sent with each question while the side's switch is on.
  AiMemory memory = AiMemory.I;

  /// Milliseconds from sending to the first streamed word of the last answer (null: not streamed). Diagnostics/tests.
  int? lastFirstTokenMs;

  final Map<AppSide, AiSession> _sessions = {AppSide.fa: AiSession(), AppSide.ja: AiSession()};
  AiSession session(AppSide side) => _sessions[side]!;

  final SingleFlight<String, AiMessage> _flight = SingleFlight();
  final Map<AppSide, Future<void>> _loaded = {};

  /// Saved between launches. Off by default under `flutter test` (each test starts with an empty chat); a test of
  /// the history turns it on.
  bool persist = !_underTest;
  static final bool _underTest = () {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }();

  static String _key(AppSide side) => 'ai.chat.${side.name}';

  /// Loads the side's saved chat once (before the screen shows it). Never throws.
  Future<void> ensureLoaded(AppSide side) => _loaded[side] ??= () async {
        if (!persist) return;
        try {
          final raw = (await SharedPreferences.getInstance()).getString(_key(side));
          if (raw == null || session(side).messages.isNotEmpty) return;
          session(side).loadJson(jsonDecode(raw) as Map<String, dynamic>, lookup: await _lookup());
        } catch (_) {
          /* a broken save starts an empty chat */
        }
      }();

  Future<void> save(AppSide side) async {
    if (!persist) return;
    try {
      final p = await SharedPreferences.getInstance();
      final s = session(side);
      if (s.messages.isEmpty) {
        await p.remove(_key(side));
      } else {
        await p.setString(_key(side), jsonEncode(s.toJson()));
      }
    } catch (_) {}
  }

  /// «پاک کردن تاریخچه» / 「履歴を消す」: the chat, its memory summary and the saved copy.
  Future<void> clearHistory(AppSide side) async {
    session(side).clear();
    await save(side);
  }

  /// The streaming API when the app's client (or a test fake) has it.
  AssistantStreamApi? get _streamApi {
    final o = apiOverride;
    if (o != null) return o is AssistantStreamApi ? o as AssistantStreamApi : null;
    if (!AppServices.isReady) return null;
    final a = AppServices.I.api;
    return a is AssistantStreamApi ? a as AssistantStreamApi : null;
  }

  /// The memory part of a request: the notes while memory is on, else "memory_off" (no "remember this?" either).
  void _addMemory(AppSide side, Map<String, dynamic> body) {
    if (!memory.enabled(side)) {
      body['memory_off'] = true;
      return;
    }
    final notes = memory.forRequest(side);
    if (notes.isNotEmpty) body['memory'] = notes;
  }

  AssistantApi? get _api {
    if (apiOverride != null) return apiOverride;
    if (!AppServices.isReady) return null;
    final a = AppServices.I.api;
    return a is AssistantApi ? a as AssistantApi : null;
  }

  bool get online {
    if (onlineOverride != null) return onlineOverride!();
    if (!AppServices.isReady) return true;
    return AppServices.I.connectivity.deviceOnline;
  }

  Future<ReadingLookup> _lookup() async {
    if (lookupOverride != null) return lookupOverride!;
    final db = DictDb.instance;
    try {
      if (!db.isReady) await db.open();
    } catch (_) {
      /* no dictionary: readings stay "AI" */
    }
    return db.isReady ? db.readingsOf : (_) => const <String>[];
  }

  /// Sends [text] (with the optional item it is about) and adds both turns to the side's chat on success.
  /// Throws [ApiException] (offline, quota with resetAt, …); the user's message is then NOT kept, so it can be sent again.
  Future<AiMessage> ask(AppSide side, String text, {AssistantContext? context, String? mode}) {
    final s = session(side);
    final msg = text.trim();
    return _flight('${side.name}|${s.messages.length}|${mode ?? ''}|$msg', () async {
      if (!online) throw ApiException(ApiErrorKind.offline, endpoint: '/v1/assistant');
      final api = _api;
      if (api == null) throw ApiException(ApiErrorKind.serverUnreachable, endpoint: '/v1/assistant');
      final body = s.bodyFor(msg, side, context: context, mode: mode);
      await memory.ensureLoaded(side);
      _addMemory(side, body);
      final j = await api.assistant(body);
      final reply = (j['reply'] as String? ?? '').trim();
      if (reply.isEmpty) throw ApiException(ApiErrorKind.badOutput, endpoint: '/v1/assistant', messageRaw: 'empty');
      final m = messageFromJson(j, lookup: await _lookup());
      s.applySummary(j['summary'] as String?);
      s.messages
        ..add(AiMessage.user(msg, context: context, at: DateTime.now()))
        ..add(m);
      unawaited(save(side));
      return m;
    });
  }

  /// Like [ask], but the answer streams: [onDelta] gets the whole answer text so far (raw ruby markup) each time a
  /// new piece arrives, so the screen draws it and the voice can start on the first sentence. Falls back to [ask]
  /// when the client cannot stream. The returned message is the server's final, cleaned answer.
  Future<AiMessage> askStream(AppSide side, String text, {AssistantContext? context, String? mode, void Function(String soFar)? onDelta}) {
    final stream = _streamApi;
    if (stream == null) return ask(side, text, context: context, mode: mode);
    final s = session(side);
    final msg = text.trim();
    return _flight('${side.name}|${s.messages.length}|${mode ?? ''}|$msg', () async {
      if (!online) throw ApiException(ApiErrorKind.offline, endpoint: '/v1/assistant');
      final body = s.bodyFor(msg, side, context: context, mode: mode);
      await memory.ensureLoaded(side);
      _addMemory(side, body);
      final sw = Stopwatch()..start();
      lastFirstTokenMs = null;
      final buf = StringBuffer();
      Map<String, dynamic>? done;
      await for (final ev in stream.assistantStream(body)) {
        if (ev.isDelta) {
          lastFirstTokenMs ??= sw.elapsedMilliseconds;
          buf.write(ev.text);
          onDelta?.call(buf.toString());
        } else if (ev.isDone) {
          done = ev.data;
        }
      }
      final j = done;
      if (j == null) throw ApiException(ApiErrorKind.badOutput, endpoint: '/v1/assistant', messageRaw: 'stream ended without an answer');
      final reply = (j['reply'] as String? ?? '').trim();
      if (reply.isEmpty) throw ApiException(ApiErrorKind.badOutput, endpoint: '/v1/assistant', messageRaw: 'empty');
      final m = messageFromJson(j, lookup: await _lookup());
      // a suggestion already in memory is not offered again
      m.remember.removeWhere((r) => memory.contains(side, r));
      s.applySummary(j['summary'] as String?);
      s.messages
        ..add(AiMessage.user(msg, context: context, at: DateTime.now()))
        ..add(m);
      unawaited(save(side));
      return m;
    });
  }

  DateTime? _warmedAt;

  /// Opening the AI tab: a cheap GET /v1/ping (no AI call) so the connection (DNS, TLS) and the server are warm by
  /// the time the first question is sent. At most once every 4 minutes; never in tests with a fake API.
  Future<void> warmUp() async {
    if (apiOverride != null || !AppServices.isReady || !online) return;
    final now = DateTime.now();
    if (_warmedAt != null && now.difference(_warmedAt!) < const Duration(minutes: 4)) return;
    _warmedAt = now;
    try {
      await AppServices.I.api.ping();
    } catch (_) {
      _warmedAt = null;
    }
  }

  /// Saves a suggested note into memory (or just drops the suggestion) and updates the saved chat.
  Future<bool> resolveRemember(AppSide side, AiMessage m, String note, {required bool keep}) async {
    m.remember.remove(note);
    var added = false;
    if (keep) {
      await memory.ensureLoaded(side);
      added = await memory.add(side, note, fromAi: true);
    }
    unawaited(save(side));
    return added;
  }

  /// Tests: forget both chats.
  void debugReset() {
    for (final s in _sessions.values) {
      s.clear();
    }
    apiOverride = null;
    lookupOverride = null;
    onlineOverride = null;
    lastFirstTokenMs = null;
    memory = AiMemory.I..debugReset();
    _loaded.clear();
    persist = !_underTest;
  }
}
