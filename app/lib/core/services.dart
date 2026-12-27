import 'dart:async';

import 'package:flutter/services.dart';

import '../audio/irodori_pack.dart';
import '../audio/voice_service.dart';
import '../features/readings/reading_resolver.dart';
import 'api/api_client.dart';
import 'connectivity/connectivity_service.dart';
import 'offline_queue.dart';
import 'storage/app_database.dart';
import 'storage/settings_store.dart';

/// Tiny service container, created once in main() before runApp.
class AppServices {
  AppServices({required this.settings, required this.db, required this.connectivity, required this.api, required this.queue});

  final SettingsStore settings;
  final AppDatabase db;
  final ConnectivityService connectivity;
  final CrimsonApi api;
  final TranslationQueue queue;

  static AppServices? _instance;
  static AppServices get I {
    final i = _instance;
    if (i == null) throw StateError('AppServices not initialized');
    return i;
  }

  static bool get isReady => _instance != null;
  static set instance(AppServices s) => _instance = s;

  static Future<AppServices> init() async {
    final settings = await SettingsStore.load();
    IrodoriStore.serverUrl = () => settings.baseUrl;
    final db = await AppDatabase.open();
    final connectivity = ConnectivityService();
    final api = ApiClient(
      config: settings,
      isDeviceOnline: () => connectivity.deviceOnline,
      onError: (e) {
        connectivity.reportFailure(e.kind);
        unawaited(
          db.logError(kind: e.kind.code, httpStatus: e.httpStatus, message: e.messageRaw ?? e.messageFa, endpoint: e.endpoint),
        );
      },
      onSuccess: connectivity.reportSuccess,
    );
    connectivity.pinger = () async {
      try {
        final r = await api.ping();
        if (r.ok) connectivity.reportServerVersion(r.version);
        return r.ok;
      } catch (_) {
        return false;
      }
    };
    // Context choice for words with several readings (cached; never asked offline).
    try {
      final readings = await ReadingResolver.open();
      readings
        ..api = api
        ..isOnline = (() => connectivity.deviceOnline);
      api
        ..translateExtras = readings.translateExtras
        ..onTranslated = readings.absorbTranslation;
    } catch (_) {
      /* without the cache the romaji shows every reading unresolved */
    }
    // Voices (bundled clips, on-device VOICEVOX, Gemini TTS, phone TTS). Never blocks start-up on failure.
    try {
      await VoiceService.init(api: api);
    } catch (_) {
      /* without voices the speaker buttons hide themselves */
    }
    final queue = TranslationQueue(db: db, api: api, connectivity: connectivity);
    final s = AppServices(settings: settings, db: db, connectivity: connectivity, api: api, queue: queue);
    _instance = s;
    await queue.init();
    unawaited(connectivity.start());
    // Re-ping whenever the server settings change.
    settings.addListener(() => unawaited(connectivity.checkServer()));
    return s;
  }
}

/// Haptic feedback that respects the user's setting.
class Haptics {
  static bool get _on => !AppServices.isReady || AppServices.I.settings.haptics;
  static void tap() {
    if (_on) HapticFeedback.selectionClick();
  }

  static void light() {
    if (_on) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (_on) HapticFeedback.mediumImpact();
  }

  static void heavy() {
    if (_on) HapticFeedback.heavyImpact();
  }
}
