// The AI helper's voice: reading answers aloud (sentence by sentence, each in its own language's engine) and the
// small saved settings (auto-read, the mic language). The engines themselves are the app's: VoiceService for
// Japanese (VOICEVOX / the user's chosen voice, Mecari readings) and Persian (Edge Dilara/Farid, offline Piper,
// Gemini only when the user picked it). The helper always asks for a NEUTRAL style: on Japanese the downloaded
// voice's neutral style of the same speaker (or the slot's neutral style), on Persian the neutral emotion (so the
// Gemini emotion layer is never switched on by the helper).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio/fa/fa_voices.dart' show FaEngine;
import '../../audio/voice_service.dart';
import 'assistant_logic.dart';
import 'assistant_voice_logic.dart';

/// What the reader needs from the voice engine (a fake implements it in tests: no real TTS there).
abstract class ReaderBackend {
  ValueListenable<Playback> get state;
  Future<void> speak(SpeakRequest r);
  Future<void> stop();
  /// The request for one sentence in a neutral style (and [rate], e.g. 0.75 for slow replay).
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate});
}

class VoiceReaderBackend implements ReaderBackend {
  VoiceReaderBackend(this.vs);
  final VoiceService vs;
  @override
  ValueListenable<Playback> get state => vs.state;
  @override
  Future<void> speak(SpeakRequest r) => vs.speak(r);
  @override
  Future<void> stop() => vs.stop();
  @override
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate}) async {
    if (u.lang == 'fa') {
      return SpeakRequest(u.speak, lang: 'fa', key: key, rate: rate, fa: const FaSpec(FaEngine.auto, emotion: 'neutral'));
    }
    final sel = vs.prefs.selection.copyWith(emotion: 'neutral', effect: 'none');
    final pack = vs.prefs.packVoice;
    if (pack != null && vs.prefs.onDevice) {
      final n = await vs.neutralPackFor(pack);
      if (n != null) return SpeakRequest(u.speak, key: key, rate: rate, voice: sel, pack: n);
      // the chosen voice has no neutral style: the slot's neutral voice reads instead (never an emotional style)
      return SpeakRequest(u.speak, key: key, rate: rate, voice: sel, character: true);
    }
    return SpeakRequest(u.speak, key: key, rate: rate, voice: sel);
  }
}

/// Reads one answer at a time. [current] is the sentence being read (for highlighting); [messageKey] which answer.
class AssistantReader extends ChangeNotifier {
  AssistantReader({ReaderBackend? backend}) : _backendOverride = backend;
  final ReaderBackend? _backendOverride;
  ReaderBackend? get backend => _backendOverride ?? (VoiceService.maybe == null ? null : VoiceReaderBackend(VoiceService.I));

  List<SpeechUnit> units = const [];
  Object? messageKey;
  int current = -1;
  bool playing = false;
  bool paused = false;
  String? error;
  int _gen = 0;

  /// The engine that read the last sentence (VOICEVOX / Edge / Piper / Gemini …), for the small label.
  String engine = '';

  bool isReading(Object key) => messageKey == key && (playing || paused);

  /// Starts reading [m] from its first sentence (or from where it was paused).
  Future<void> play(Object key, AiMessage m) async {
    final b = backend;
    if (b == null) {
      error = 'no-voice';
      notifyListeners();
      return;
    }
    if (messageKey != key) {
      units = speechUnits(m);
      current = 0;
    } else if (!paused || current < 0 || current >= units.length) {
      current = 0;
    }
    messageKey = key;
    paused = false;
    playing = true;
    error = null;
    final gen = ++_gen;
    notifyListeners();
    while (gen == _gen && current < units.length) {
      final u = units[current];
      final k = 'ai-read:${identityHashCode(key)}:$current';
      final req = await b.requestFor(u, k);
      // the NEXT sentence is made while this one plays, so sentences follow each other without a wait for the
      // voice (the answer used to be read in pieces with a pause before every sentence)
      if (b is VoiceReaderBackend && current + 1 < units.length) {
        final n = current + 1;
        unawaited(b.requestFor(units[n], 'ai-read:${identityHashCode(key)}:$n').then(b.vs.prefetchRequest).catchError((Object _) {}));
      }
      final ok = await _speakAndWait(b, req, k, gen);
      if (gen != _gen) return;
      if (!ok) {
        playing = false;
        notifyListeners();
        return;
      }
      current++;
      notifyListeners();
    }
    if (gen == _gen) {
      playing = false;
      current = -1;
      notifyListeners();
    }
  }

  Future<bool> _speakAndWait(ReaderBackend b, SpeakRequest r, String key, int gen) async {
    final done = Completer<bool>();
    var started = false;
    void check() {
      if (done.isCompleted) return;
      final s = b.state.value;
      if (gen != _gen) return done.complete(false);
      if (s.key != key) {
        if (started) done.complete(true); // something else took over the player
        return;
      }
      if (s.error != null) {
        error = s.error;
        return done.complete(false);
      }
      if (s.engine.isNotEmpty) engine = s.engine;
      if (s.playing || s.loading) {
        started = true;
      } else if (started) {
        done.complete(true);
      }
    }

    b.state.addListener(check);
    try {
      await b.speak(r);
      check();
      // a backend whose speak() already waited for the end of playback
      if (!done.isCompleted && b.state.value.key == key && !b.state.value.playing && !b.state.value.loading) {
        if (b.state.value.error != null) {
          error = b.state.value.error;
          done.complete(false);
        } else {
          done.complete(true);
        }
      }
      return await done.future.timeout(const Duration(seconds: 90), onTimeout: () => false);
    } finally {
      b.state.removeListener(check);
    }
  }

  /// Pause: stops the voice now and remembers the sentence; [play] goes on from it.
  Future<void> pause() async {
    if (!playing) return;
    _gen++;
    playing = false;
    paused = true;
    notifyListeners();
    await backend?.stop();
  }

  Future<void> stop() async {
    _gen++;
    final was = playing || paused;
    playing = false;
    paused = false;
    current = -1;
    notifyListeners();
    if (was) await backend?.stop();
  }

  /// Plays one sentence (e.g. a practice phrase) at [rate]; resolves when it has finished.
  Future<bool> say(SpeechUnit u, {double? rate}) async {
    final b = backend;
    if (b == null) return false;
    await stop();
    final gen = ++_gen;
    final k = 'ai-say:${u.lang}:${rate ?? 1}:${u.speak}';
    playing = true;
    notifyListeners();
    final ok = await _speakAndWait(b, await b.requestFor(u, k, rate: rate), k, gen);
    if (gen == _gen) {
      playing = false;
      notifyListeners();
    }
    return ok;
  }
}

/// Saved voice settings of the AI helper (per side).
class AssistantVoicePrefs {
  AssistantVoicePrefs._();
  static Map<String, Object>? debugValues;

  static Future<SharedPreferences?> _sp() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> autoRead(bool jaSide) async {
    final d = debugValues;
    if (d != null) return d['autoRead.$jaSide'] == true;
    // unset → the global voice sheet's «پخش خودکار» / 「自動で読む」
    return (await _sp())?.getBool('assistant.autoRead.${jaSide ? 'ja' : 'fa'}') ?? (VoiceService.maybe?.prefs.autoPlay ?? false);
  }

  static Future<void> setAutoRead(bool jaSide, bool v) async {
    final d = debugValues;
    if (d != null) {
      d['autoRead.$jaSide'] = v;
      return;
    }
    await (await _sp())?.setBool('assistant.autoRead.${jaSide ? 'ja' : 'fa'}', v);
  }

  static Future<String> sttLang(bool jaSide, {bool practice = false}) async {
    final k = 'assistant.stt.${practice ? 'practice' : 'chat'}.${jaSide ? 'ja' : 'fa'}';
    final d = debugValues;
    final v = d != null ? d[k] as String? : (await _sp())?.getString(k);
    return (v == 'fa' || v == 'ja') ? v! : sttLangFor(jaSide: jaSide, practice: practice);
  }

  static Future<void> setSttLang(bool jaSide, String lang, {bool practice = false}) async {
    final k = 'assistant.stt.${practice ? 'practice' : 'chat'}.${jaSide ? 'ja' : 'fa'}';
    final d = debugValues;
    if (d != null) {
      d[k] = lang;
      return;
    }
    await (await _sp())?.setString(k, lang);
  }
}
