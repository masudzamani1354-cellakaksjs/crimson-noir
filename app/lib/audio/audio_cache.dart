// Synthesised-audio cache (user feedback 2026-12-26: slow first sound). Two levels, both keyed by
// voice + text + prosody + effect chain (a sha1):
//   memory — an LRU of the FINAL wav (effects already applied), so a repeated phrase starts at once;
//   disk   — <temp>/vv/<key>.wav + .json (mora timings), pruned to [maxFiles] / [maxBytes], oldest first.
// The disk cache lives ONLY in the temporary directory. It never touches the downloaded voices in
// <app support>/voicevox (models, Open JTalk dictionary): [isProtectedVoicePath] guards every delete.
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

typedef Moras = List<(String, int, int)>;

class CachedAudio {
  const CachedAudio(this.wav, this.moras);
  final Uint8List wav;
  final Moras moras;
}

/// True for anything inside a downloaded-voice folder (<app support>/voicevox/…): never deleted by cache code.
bool isProtectedVoicePath(String path) {
  final parts = p.split(p.normalize(path));
  return parts.contains('voicevox');
}

String audioKey(List<Object?> parts) => sha1.convert(utf8.encode(parts.join('|'))).toString();

class AudioLru {
  AudioLru({this.maxEntries = 96, this.maxBytes = 24 << 20});
  final int maxEntries;
  final int maxBytes;
  final LinkedHashMap<String, CachedAudio> _m = LinkedHashMap();
  int _bytes = 0;

  CachedAudio? get(String key) {
    final v = _m.remove(key);
    if (v != null) _m[key] = v; // most recent last
    return v;
  }

  void put(String key, CachedAudio v) {
    final old = _m.remove(key);
    if (old != null) _bytes -= old.wav.length;
    _m[key] = v;
    _bytes += v.wav.length;
    while (_m.length > maxEntries || _bytes > maxBytes) {
      final k = _m.keys.first;
      _bytes -= _m.remove(k)!.wav.length;
    }
  }

  bool contains(String key) => _m.containsKey(key);
  int get length => _m.length;
  int get bytes => _bytes;
  void clear() {
    _m.clear();
    _bytes = 0;
  }
}

class DiskAudioCache {
  DiskAudioCache(this.dir, {this.maxFiles = 600, this.maxBytes = 96 << 20});
  final Directory dir;
  final int maxFiles;
  final int maxBytes;
  int _writes = 0;

  CachedAudio? read(String key) {
    try {
      final w = File(p.join(dir.path, '$key.wav')), j = File(p.join(dir.path, '$key.json'));
      if (!w.existsSync() || !j.existsSync()) return null;
      final m = jsonDecode(j.readAsStringSync()) as List;
      return CachedAudio(w.readAsBytesSync(), [for (final x in m) ((x as List)[0] as String, (x[1] as num).toInt(), (x[2] as num).toInt())]);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, CachedAudio a) async {
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      await File(p.join(dir.path, '$key.wav')).writeAsBytes(a.wav);
      await File(p.join(dir.path, '$key.json')).writeAsString(jsonEncode([for (final m in a.moras) [m.$1, m.$2, m.$3]]));
      if (++_writes % 25 == 1) prune();
    } catch (_) {}
  }

  /// Removes the oldest cached files beyond the limits. Only files named <sha1>.wav/.json in [dir] are touched.
  void prune() {
    try {
      if (isProtectedVoicePath(dir.path)) return;
      final files = dir.listSync().whereType<File>().where((f) => RegExp(r'^[0-9a-f]{40}\.(wav|json)$').hasMatch(p.basename(f.path))).toList()
        ..sort((a, b) => a.statSync().modified.compareTo(b.statSync().modified));
      var total = files.fold<int>(0, (s, f) => s + f.lengthSync());
      var n = files.length;
      for (final f in files) {
        if (n <= maxFiles && total <= maxBytes) break;
        if (isProtectedVoicePath(f.path)) continue;
        total -= f.lengthSync();
        f.deleteSync();
        n--;
      }
    } catch (_) {}
  }
}
