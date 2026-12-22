// Synthetic finger-writing samples built from real KanjiVG strokes (shared by the stroke tests).
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';

/// "Handwriting": canvas scale + offset, a sine wobble across the stroke, jitter, and a slightly
/// shortened start / overshot end — what a finger on a phone really produces.
List<List<Offset>> handwrite(List<List<Offset>> strokes, {double wobble = 3, double scale = 3.2, int seed = 1}) {
  final rnd = math.Random(seed);
  return [
    for (final (k, s) in strokes.indexed)
      () {
        final dense = resample(s, 40);
        final out = <Offset>[];
        for (var i = 0; i < dense.length; i++) {
          final t = i / (dense.length - 1);
          final dir = i == 0 ? dense[1] - dense[0] : dense[i] - dense[i - 1];
          final len = dir.distance == 0 ? 1.0 : dir.distance;
          final normal = Offset(-dir.dy / len, dir.dx / len);
          final w = math.sin(t * math.pi * 3 + k) * wobble + (rnd.nextDouble() - 0.5) * wobble * 0.6;
          out.add(dense[i] + normal * w);
        }
        // ~1.5 units short at the start, ~2 units of overshoot at the end (absolute, like a finger)
        final step = polylineLength(dense) / (dense.length - 1);
        final skip = step <= 0 ? 0 : (1.5 / step).ceil().clamp(0, 3);
        final d = out.last - out[out.length - 2];
        final tail = out.last + (d.distance == 0 ? Offset.zero : d / d.distance * 2);
        return [...out.skip(skip), tail].map((p) => p * scale + const Offset(37, 52)).toList();
      }(),
  ];
}

/// Opens the built dictionary asset (null when it has not been built in this checkout).
DictDb? openDictAsset() {
  final asset = File('assets/db/dict.sqlite.gz');
  if (!asset.existsSync()) return null;
  final dir = Directory.systemTemp.createTempSync('cn_strokes');
  final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
  return DictDb.openFile(f.path);
}

List<List<Offset>> kvg(DictDb db, String ch) => [for (final d in db.strokes(ch)!.paths) ParsedStroke.parse(d).points];
