// Memory guard (audit 2026-12-27): when Android asks apps to trim memory (onTrimMemory / onLowMemory, which Flutter
// forwards as WidgetsBindingObserver.didHaveMemoryPressure), drop every cache that can be rebuilt, so a 7-hour
// session on a small phone is not killed in the background and does not slow down.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class MemoryGuard with WidgetsBindingObserver {
  MemoryGuard._();
  static final MemoryGuard I = MemoryGuard._();

  final Map<String, VoidCallback> _trimmers = {};
  bool _installed = false;

  /// Number of trims so far (logs / tests).
  int trims = 0;

  /// Register a cache to drop under memory pressure. Same [name] replaces the earlier callback.
  void register(String name, VoidCallback trim) => _trimmers[name] = trim;
  void unregister(String name) => _trimmers.remove(name);

  @visibleForTesting
  Iterable<String> get names => _trimmers.keys;

  void install() {
    if (_installed) return;
    _installed = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didHaveMemoryPressure() => trim();

  /// Drops every registered cache. Never throws.
  void trim() {
    trims++;
    for (final e in _trimmers.entries.toList()) {
      try {
        e.value();
      } catch (err) {
        debugPrint('[memory] trim ${e.key} failed: $err');
      }
    }
    debugPrint('[memory] trimmed ${_trimmers.length} caches');
  }
}
