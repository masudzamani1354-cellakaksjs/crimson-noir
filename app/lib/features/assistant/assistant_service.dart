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

class AssistantService {
  AssistantService._();
  static final AssistantService I = AssistantService._();

  /// Tests and screenshots: a fake API (never the network).
  AssistantApi? apiOverride;

  /// Tests: the dictionary used for the reading check.
  ReadingLookup? lookupOverride;

  /// Tests: whether the device is online.
  bool Function()? onlineOverride;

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

  /// Tests: forget both chats.
  void debugReset() {
    for (final s in _sessions.values) {
      s.clear();
    }
    apiOverride = null;
    lookupOverride = null;
    onlineOverride = null;
    _loaded.clear();
    persist = !_underTest;
  }
}
