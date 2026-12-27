// Work that would freeze the UI thread for more than a frame (decoding megabytes of JSON, gunzipping a dictionary,
// unpacking a zip, scanning a big table) runs here, on a short-lived background isolate (audit 2026-12-27).
// Under `flutter test` it runs inline (no isolates in the fake-async test zone), so tests stay deterministic.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

class OffMain {
  OffMain._();

  /// Off the UI thread on devices; inline in tests and on the web.
  static bool enabled = !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  /// JSON shorter than this is decoded inline (an isolate hop costs more than decoding a small document).
  static int jsonInlineChars = 64 * 1024;

  /// Runs [f] on a background isolate (when [enabled]); [f] must not capture the UI's objects.
  static Future<R> run<R>(R Function() f, {String debugName = 'cn-off-main'}) {
    if (!enabled) return Future(f);
    return Isolate.run(f, debugName: debugName);
  }

  static Future<dynamic> decodeJson(String s) =>
      s.length < jsonInlineChars ? Future.value(jsonDecode(s)) : run(() => jsonDecode(s), debugName: 'cn-json');

  static Future<dynamic> decodeGzJson(Uint8List gz) =>
      run(() => jsonDecode(utf8.decode(gzip.decode(gz))), debugName: 'cn-gzjson');

  /// Reads a (possibly large) UTF-8 JSON file without blocking the UI.
  static Future<dynamic> readJsonFile(String path) => run(() => jsonDecode(File(path).readAsStringSync()), debugName: 'cn-jsonfile');
}

/// Shares one in-flight load per key: concurrent callers get the same future; a failure is not kept, so the next
/// call loads again.
class SingleFlight<K, V> {
  final Map<K, Future<V>> _inFlight = {};

  Future<V> call(K key, Future<V> Function() load) {
    final f = _inFlight[key];
    if (f != null) return f;
    final g = load();
    _inFlight[key] = g;
    g.then((_) {
      _inFlight.remove(key);
    }, onError: (Object _) {
      _inFlight.remove(key);
    });
    return g;
  }

  bool isLoading(K key) => _inFlight.containsKey(key);
}

/// Drops stale results: each [next] call gets a ticket; [isCurrent] is true only for the latest one. Used by
/// search-as-you-type so a slow query for an old keystroke never overwrites the newer results.
class LatestOnly {
  int _n = 0;
  int next() => ++_n;
  bool isCurrent(int ticket) => ticket == _n;
}
