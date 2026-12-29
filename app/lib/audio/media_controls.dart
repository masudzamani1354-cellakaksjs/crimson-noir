// The app's voice outside the screen: the global mini-player (widgets/mini_player.dart), the Android media
// notification + lock screen + headset buttons (CnMedia.kt) all drive the same VoiceService through here.
//   play     → resume after a pause, else play the last item again
//   pause    → pause
//   toggle   → headset button (one press): pause / resume
//   next     → the next sentence of the list the current screen registered ([VoiceQueue]); none → nothing
//   previous → repeat the current item from the start
//   stop     → stop and hide the controls
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/mode/app_side.dart';
import 'voice_service.dart';

/// Sentences a screen offers to «next sentence» (dialogue lines, conversation turns, phrasebook rows…).
/// The screen sets it while it is open; the item playing now is found by its key.
class VoiceQueue extends ChangeNotifier {
  VoiceQueue._();
  static final VoiceQueue I = VoiceQueue._();

  List<SpeakRequest Function()> _items = const [];
  List<String> _keys = const [];
  Object? _owner;

  /// [items] in reading order; [keys] their SpeakRequest keys (to know which one plays).
  void set(Object owner, List<String> keys, List<SpeakRequest Function()> items) {
    _owner = owner;
    _keys = keys;
    _items = items;
    notifyListeners();
  }

  /// The screen closed: forget its list (only if it is still the owner).
  void clear(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _keys = const [];
    _items = const [];
    notifyListeners();
  }

  /// The request after [key], or null at the end / when [key] is not in the list.
  SpeakRequest? after(String? key) {
    final i = key == null ? -1 : _keys.indexOf(key);
    if (i < 0 || i + 1 >= _items.length) return null;
    return _items[i + 1]();
  }

  bool hasNext(String? key) {
    final i = key == null ? -1 : _keys.indexOf(key);
    return i >= 0 && i + 1 < _items.length;
  }
}

class MediaControls {
  MediaControls._();
  static final MediaControls I = MediaControls._();
  static const _ch = MethodChannel('crimson_noir/media');

  VoiceService? _vs;
  String _lastSent = '';
  bool _shown = false;

  /// Tests: commands sent to the platform.
  @visibleForTesting
  final List<String> sent = [];
  @visibleForTesting
  bool platformOverride = false;

  bool get _android {
    if (platformOverride) return true;
    try {
      return !kIsWeb && Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  void attach(VoiceService vs) {
    _vs?.state.removeListener(_onState);
    _vs = vs;
    vs.state.addListener(_onState);
    if (_android && !platformOverride) {
      _ch.setMethodCallHandler((c) async {
        if (c.method == 'command' && c.arguments is String) await command(c.arguments as String);
      });
    }
  }

  /// One button press (mini-player, notification, lock screen, headset).
  Future<void> command(String cmd) async {
    final vs = _vs ?? VoiceService.maybe;
    if (vs == null) return;
    switch (cmd) {
      case 'play':
        if (vs.paused) {
          await vs.resume();
        } else if (!vs.state.value.playing) {
          await vs.repeat();
        }
      case 'pause':
        await vs.pause();
      case 'toggle':
        if (vs.state.value.playing) {
          await vs.pause();
        } else {
          await command('play');
        }
      case 'next':
        final n = VoiceQueue.I.after(vs.state.value.key);
        if (n != null) await vs.speak(n);
      case 'previous':
        await vs.repeat();
      case 'stop':
        await vs.stop();
        await _clear();
    }
  }

  void _onState() {
    final vs = _vs;
    if (vs == null || !_android) return;
    final st = vs.state.value;
    final r = vs.lastRequest;
    final active = r != null && (st.playing || st.loading || vs.paused);
    if (!active) {
      // keep the notification a little after the end so «repeat» is one tap away; hide on stop
      return;
    }
    final title = r.text.length > 60 ? '${r.text.substring(0, 58)}…' : r.text;
    final sub = isJaSide ? 'Crimson Noir · ${st.engine}' : 'Crimson Noir · ${st.engine}';
    final sig = '$title|${st.playing}|${st.engine}';
    if (sig == _lastSent) return;
    _lastSent = sig;
    _shown = true;
    final args = {'title': title, 'subtitle': sub, 'playing': st.playing || st.loading, 'posMs': st.posMs, 'durMs': st.durMs};
    if (platformOverride) {
      sent.add('update:${args['playing']}:$title');
      return;
    }
    unawaited(_ch.invokeMethod('update', args).catchError((_) => null));
  }

  Future<void> _clear() async {
    if (!_shown) return;
    _shown = false;
    _lastSent = '';
    if (platformOverride) {
      sent.add('clear');
      return;
    }
    try {
      await _ch.invokeMethod('clear');
    } catch (_) {}
  }
}
