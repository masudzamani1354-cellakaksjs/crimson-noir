// «حافظه» (Persian side) / 「メモリー」 (Japanese side): what the AI helper remembers about the user ACROSS chats —
// short notes such as their name, level, goals, interests and mistakes they keep making.
//  • Kept ONLY on this device (SharedPreferences ai.memory.fa / ai.memory.ja), one memory per side (the two sides are
//    separate modes).
//  • Sent with a question only while the side's switch is on (compactly: the note texts, ≤ maxNotes, ≤ maxChars
//    each). Off → nothing is sent and the AI makes no "remember this?" suggestions.
//  • The user sees, adds, edits and deletes every note on the memory screen; a note the AI suggests is saved only
//    when the user taps «به خاطر بسپار» / 「おぼえる」.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/mode/app_side.dart';

class AiMemoryNote {
  AiMemoryNote({required this.id, required this.text, required this.at, this.fromAi = false});
  final String id;
  String text;
  final DateTime at;

  /// Suggested by the AI (and accepted by the user) rather than typed by the user.
  final bool fromAi;

  Map<String, dynamic> toJson() => {'id': id, 't': text, 'at': at.millisecondsSinceEpoch, if (fromAi) 'ai': true};
  static AiMemoryNote? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = (j['t'] as String? ?? '').trim();
    if (t.isEmpty) return null;
    return AiMemoryNote(
      id: j['id'] as String? ?? '${t.hashCode}',
      text: t,
      at: j['at'] is num ? DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()) : DateTime.now(),
      fromAi: j['ai'] == true,
    );
  }
}

class _SideMemory {
  final List<AiMemoryNote> notes = [];
  bool enabled = true;
}

/// Normalises a note: one line, trimmed, cut at [AiMemory.maxChars].
String cleanMemoryNote(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > AiMemory.maxChars ? t.substring(0, AiMemory.maxChars) : t;
}

class AiMemory extends ChangeNotifier {
  AiMemory();
  static final AiMemory I = AiMemory();

  static const maxNotes = 30;
  static const maxChars = 160;

  /// Saved between launches; off under `flutter test` unless a test turns it on.
  bool persist = !_underTest;
  static final bool _underTest = () {
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }();

  final Map<AppSide, _SideMemory> _m = {AppSide.fa: _SideMemory(), AppSide.ja: _SideMemory()};
  final Map<AppSide, Future<void>> _loaded = {};
  int _seq = 0;

  static String _key(AppSide side) => 'ai.memory.${side.name}';

  List<AiMemoryNote> notes(AppSide side) => List.unmodifiable(_m[side]!.notes);
  bool enabled(AppSide side) => _m[side]!.enabled;

  /// What goes with a question: the note texts while the switch is on, else nothing.
  List<String> forRequest(AppSide side) => enabled(side) ? [for (final n in _m[side]!.notes) n.text] : const [];

  bool contains(AppSide side, String text) {
    final t = cleanMemoryNote(text);
    return _m[side]!.notes.any((n) => n.text == t);
  }

  Future<void> ensureLoaded(AppSide side) => _loaded[side] ??= () async {
        if (!persist) return;
        try {
          final raw = (await SharedPreferences.getInstance()).getString(_key(side));
          if (raw == null) return;
          final j = jsonDecode(raw);
          if (j is! Map) return;
          final m = _m[side]!;
          m.enabled = j['on'] != false;
          m.notes
            ..clear()
            ..addAll([for (final n in (j['n'] as List? ?? const [])) ?AiMemoryNote.fromJson(n)]);
          notifyListeners();
        } catch (_) {
          /* a broken save starts empty */
        }
      }();

  Future<void> _save(AppSide side) async {
    notifyListeners();
    if (!persist) return;
    try {
      final p = await SharedPreferences.getInstance();
      final m = _m[side]!;
      await p.setString(_key(side), jsonEncode({'v': 1, 'on': m.enabled, 'n': [for (final n in m.notes) n.toJson()]}));
    } catch (_) {}
  }

  Future<void> setEnabled(AppSide side, bool v) async {
    _m[side]!.enabled = v;
    await _save(side);
  }

  /// Adds a note (deduped; the oldest goes when full). Returns false for an empty note or one already kept.
  Future<bool> add(AppSide side, String text, {bool fromAi = false}) async {
    final t = cleanMemoryNote(text);
    if (t.isEmpty || contains(side, t)) return false;
    final m = _m[side]!;
    m.notes.add(AiMemoryNote(id: '${DateTime.now().microsecondsSinceEpoch}-${_seq++}', text: t, at: DateTime.now(), fromAi: fromAi));
    while (m.notes.length > maxNotes) {
      m.notes.removeAt(0);
    }
    await _save(side);
    return true;
  }

  Future<void> update(AppSide side, String id, String text) async {
    final t = cleanMemoryNote(text);
    final m = _m[side]!;
    final i = m.notes.indexWhere((n) => n.id == id);
    if (i < 0) return;
    if (t.isEmpty) {
      m.notes.removeAt(i);
    } else {
      m.notes[i].text = t;
    }
    await _save(side);
  }

  Future<void> remove(AppSide side, String id) async {
    _m[side]!.notes.removeWhere((n) => n.id == id);
    await _save(side);
  }

  Future<void> clear(AppSide side) async {
    _m[side]!.notes.clear();
    await _save(side);
  }

  /// Tests.
  void debugReset() {
    for (final m in _m.values) {
      m.notes.clear();
      m.enabled = true;
    }
    _loaded.clear();
    persist = !_underTest;
  }
}
