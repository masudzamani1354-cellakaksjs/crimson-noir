// The AI helper's voice: reading answers aloud (sentence by sentence, each in its own language's engine) and the
// small saved settings (auto-read, the mic language). The engines themselves are the app's: VoiceService for
// Japanese (VOICEVOX / the user's chosen voice, Mecari readings) and Persian (Edge Dilara/Farid, offline Piper,
// Gemini only when the user picked it). The helper always asks for a NEUTRAL style: on Japanese the downloaded
// voice's neutral style of the same speaker (or the slot's neutral style), on Persian the neutral emotion (so the
// Gemini emotion layer is never switched on by the helper).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../audio/fa/fa_speech.dart' show prepareFaSpeech;
import '../../audio/fa/fa_text.dart' show splitFaSentences;
import '../../audio/fa/fa_voices.dart' show FaEngine, FaVoicePrefs, resolveFaEngine;
import '../../core/api/api_client.dart' show NeuralVoiceApi;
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

class VoiceReaderBackend implements ReaderBackend, ReaderPrefetch {
  VoiceReaderBackend(this.vs);
  final VoiceService vs;

  /// Makes the next sentence ready while the current one plays, through the voice service's own public parts only
  /// (the engines are not touched): Japanese → [VoiceService.prefetch] (the downloaded on-device voice, cached in
  /// memory); Persian with the online Edge voice → the same /v1/tts-neural request the voice will make, so the
  /// server has it cached and answers at once. Best effort: errors are ignored.
  @override
  void prefetch(SpeechUnit u) {
    if (u.lang == 'ja') {
      unawaited(vs.prefetch([u.speak]).catchError((_) => 0));
      return;
    }
    unawaited(() async {
      try {
        final api = vs.api;
        if (api is! NeuralVoiceApi) return;
        final fp = await FaVoicePrefs.load();
        // only when the Persian voice is the online Edge one (a wasted warm-up otherwise costs nothing but a request)
        if (resolveFaEngine(fp, piperInstalled: false) != FaEngine.edge) return;
        final spoken = prepareFaSpeech(u.speak).spoken;
        if (spoken.isEmpty) return;
        final piece = spoken.length >= faChunkMinChars ? splitFaSentences(spoken).first : spoken;
        final rate = vs.prefs.rate;
        await (api as NeuralVoiceApi).ttsNeural({'text': piece, 'voice': fp.edgeVoice, 'rate': edgeRatePercent(rate), if (vs.prefs.pitch != 0) 'pitch': (vs.prefs.pitch * 15).round(), 'boundaries': true});
      } catch (_) {}
    }());
  }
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

/// Optional: a backend that can make the NEXT piece of audio ready while the current one plays (gapless reading).
abstract class ReaderPrefetch {
  void prefetch(SpeechUnit u);
}

/// Reads one answer at a time, gaplessly: consecutive sentences of the same language go to the voice as ONE request
/// (the voice service then makes piece n+1 while piece n plays), and while a request plays the next one is made
/// ready ([ReaderPrefetch]). The first request of an answer is just its first sentence, so the voice starts as early
/// as possible — while the answer is still streaming ([startLive] / [feedLive] / [endLive]). [current]..[currentEnd]
/// are the sentences being read (for highlighting); [messageKey] which answer. Never word-by-word clips.
class AssistantReader extends ChangeNotifier {
  AssistantReader({ReaderBackend? backend}) : _backendOverride = backend;
  final ReaderBackend? _backendOverride;
  ReaderBackend? get backend => _backendOverride ?? (VoiceService.maybe == null ? null : VoiceReaderBackend(VoiceService.I));

  /// A request holds at most this many sentences / characters (so the highlight follows the voice closely).
  static const batchMaxUnits = 3;
  static const batchMaxChars = 260;

  List<SpeechUnit> units = const [];
  Object? messageKey;
  int current = -1;
  int currentEnd = -1;
  bool playing = false;
  bool paused = false;
  String? error;
  int _gen = 0;

  // live (streaming) state: sentences [0, _complete) are finished; more may come until endLive
  bool _live = false;
  int _complete = 0;
  Completer<void>? _more;

  /// Requests sent to the voice (tests: whole sentences, joined per batch; never single words).
  @visibleForTesting
  final List<String> spokenLog = [];

  /// The engine that read the last sentence (VOICEVOX / Edge / Piper / Gemini …), for the small label.
  String engine = '';

  bool isReading(Object key) => messageKey == key && (playing || paused);

  /// Whether unit [i] is being read now.
  bool isCurrent(int i) => i >= current && i < currentEnd;

  /// Starts reading [m] from its first sentence (or from where it was paused).
  Future<void> play(Object key, AiMessage m) async {
    final b = backend;
    if (b == null) {
      error = 'no-voice';
      notifyListeners();
      return;
    }
    if (messageKey != key || _live) {
      units = speechUnits(m);
      current = 0;
    } else if (!paused || current < 0 || current >= units.length) {
      units = speechUnits(m);
      current = 0;
    } else {
      // resume: the answer may have finished streaming meanwhile → continue in its final sentences
      final at = units[current].display;
      final fin = speechUnits(m);
      final k = fin.indexWhere((u) => u.display == at);
      units = fin;
      current = k >= 0 ? k : current.clamp(0, fin.isEmpty ? 0 : fin.length - 1);
    }
    _live = false;
    _complete = units.length;
    messageKey = key;
    await _run(b, current);
  }

  /// Streaming answer: start reading [key] as soon as its first sentence is complete.
  void startLive(Object key) {
    final b = backend;
    if (b == null) return;
    _gen++;
    messageKey = key;
    units = const [];
    _complete = 0;
    _live = true;
    current = 0;
    currentEnd = 0;
    unawaited(_run(b, 0));
  }

  /// The answer text so far ([raw], ruby markup kept). Only sentences that have ended are read.
  void feedLive(Object key, String raw) {
    if (!_live || messageKey != key) return;
    final stable = stableSpeechPrefix(raw);
    if (stable.isEmpty) return;
    final fresh = speechUnits(AiMessage.ai(stable));
    final keep = current < 0 ? 0 : current.clamp(0, units.length);
    if (fresh.length <= keep) return;
    units = [...units.take(keep), ...fresh.skip(keep)];
    _complete = units.length;
    _wake();
  }

  /// The final answer: the rest of it is read from its cleaned text (dictionary-checked readings).
  void endLive(Object key, AiMessage m, {Object? newKey}) {
    if (!_live || messageKey != key) return;
    if (newKey != null) messageKey = newKey;
    final fin = speechUnits(m);
    final done = current < 0 ? 0 : current.clamp(0, units.length);
    var from = done;
    if (done > 0) {
      final last = units[done - 1].display;
      final k = fin.indexWhere((u) => u.display == last);
      if (k >= 0) from = k + 1;
    }
    units = [...units.take(done), ...fin.skip(from.clamp(0, fin.length))];
    _complete = units.length;
    _live = false;
    _wake();
  }

  void _wake() {
    final c = _more;
    _more = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// The next request starting at [i]: one sentence for the very first one, then up to [batchMaxUnits] finished
  /// sentences of the same language.
  (SpeechUnit, int) _batch(int i, {required bool first}) {
    final u0 = units[i];
    var end = i + 1;
    var chars = u0.speak.length;
    if (!first) {
      while (end < _complete && end - i < batchMaxUnits && units[end].lang == u0.lang && chars + units[end].speak.length <= batchMaxChars) {
        chars += units[end].speak.length;
        end++;
      }
    }
    if (end == i + 1) return (u0, end);
    final sep = u0.lang == 'fa' ? ' ' : '';
    final part = units.sublist(i, end);
    return (SpeechUnit(lang: u0.lang, display: part.map((u) => u.display).join(sep), speak: part.map((u) => u.speak).join(sep), line: u0.line), end);
  }

  Future<void> _run(ReaderBackend b, int from) async {
    paused = false;
    playing = true;
    error = null;
    final gen = ++_gen;
    var i = from;
    var first = true;
    notifyListeners();
    while (gen == _gen) {
      if (i >= _complete) {
        if (!_live) break;
        final c = _more ??= Completer<void>();
        await c.future;
        continue;
      }
      final (u, end) = _batch(i, first: first);
      first = false;
      current = i;
      currentEnd = end;
      notifyListeners();
      final k = 'ai-read:${identityHashCode(messageKey)}:$i-$end';
      final req = await b.requestFor(u, k);
      if (gen != _gen) return;
      spokenLog.add(u.speak);
      // the next request is made ready while this one plays
      if (b is ReaderPrefetch && end < _complete) (b as ReaderPrefetch).prefetch(_batch(end, first: false).$1);
      final ok = await _speakAndWait(b, req, k, gen);
      if (gen != _gen) return;
      if (!ok) {
        playing = false;
        notifyListeners();
        return;
      }
      i = end;
    }
    if (gen == _gen) {
      playing = false;
      _live = false;
      current = -1;
      currentEnd = -1;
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
    _live = false;
    _wake();
    playing = false;
    paused = true;
    notifyListeners();
    await backend?.stop();
  }

  Future<void> stop() async {
    _gen++;
    _live = false;
    _wake();
    currentEnd = -1;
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
