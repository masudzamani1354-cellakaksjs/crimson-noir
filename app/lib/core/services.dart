import '../audio/media_controls.dart';
import 'notify/section_notify.dart';
import 'mode/app_side.dart';
import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../audio/engines/voicevox_device.dart';
import '../audio/irodori_pack.dart';
import '../audio/asr/asr_models.dart';
import '../audio/asr/tinyasr_speech_input.dart';
import '../audio/widgets/asr_consent.dart';
import '../features/slang/slang_store.dart';
import '../audio/voice_service.dart';
import '../features/academy/stroke_widgets.dart';
import '../features/study/study_entry.dart';
import '../features/learn/learn_pack.dart';
import '../features/readings/mecari/mecari_device.dart';
import '../features/readings/mecari/mecari_static.dart';
import '../features/readings/reading_resolver.dart';
import 'api/api_client.dart';
import 'connectivity/connectivity_service.dart';
import '../audio/fa/fa_voices.dart' show faDeviceOnline;
import 'device_tier.dart';
import 'memory_guard.dart';
import 'offline_queue.dart';
import 'storage/app_database.dart';
import 'storage/settings_store.dart';
import 'widgets/ja_text.dart';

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
    // how much this phone can take (RAM, Android version): sizes caches, engine threads, start-up warm-up
    await DeviceTier.load();
    _installMemoryGuard();
    final settings = await SettingsStore.load();
    IrodoriStore.serverUrl = () => settings.baseUrl;
    AsrModelStore.serverUrl = () => settings.baseUrl; // offline speech recognizer (Linux), GET /v1/asr/model/*
    TinyAsrSpeechInput.askDownload = askAsrDownloadFromRoot;
    SlangStore.serverUrl = () => settings.baseUrl;
    LearnPacks.serverUrl = () => settings.baseUrl; // Academy content updates (GET /v1/packs/academy-<name>)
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
      final vs = await VoiceService.init(api: api);
      // notification / lock screen / headset controls for the app's voice (Android; no-op elsewhere)
      MediaControls.I.attach(vs);
      // automatic Persian voice: online → Edge, offline → Piper
      faDeviceOnline = () => connectivity.deviceOnline && connectivity.server != ServerReach.unreachable;
    } catch (_) {
      /* without voices the speaker buttons hide themselves */
    }
    // learning tools: learner side, flashcard settings, review reminder (no new permission)
    await initLearning();
    final queue = TranslationQueue(db: db, api: api, connectivity: connectivity);
    final s = AppServices(settings: settings, db: db, connectivity: connectivity, api: api, queue: queue);
    _instance = s;
    await queue.init();
    unawaited(connectivity.start());
    // section notifications: re-send the plan for the current side (and again whenever the side changes)
    AppSideController.I.addListener(() => unawaited(SectionNotify.I.reschedule()));
    // Re-ping whenever the server settings change.
    settings.addListener(() => unawaited(connectivity.checkServer()));
    return s;
  }
}

/// Caches dropped when Android signals memory pressure (onTrimMemory). Each one is rebuilt on demand.
void _installMemoryGuard() {
  MemoryGuard.I
    ..register('romaji-memo', RomajiMemo.clear)
    ..register('kanji-outlines', StrokeTemplate.clearCache)
    ..register('mecari-static', () => MecariStatic.instanceOrNull?.trim())
    ..register('mecari-device', MecariDevice.instance.trim)
    ..register('voicevox-models', () => unawaited(VoicevoxDevice.instance.trimModels(keep: 1)))
    ..register('image-cache', () => PaintingBinding.instance.imageCache.clear())
    ..install();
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
