// Japanese-speaker side, full sweep (2026-12-30): every screen this side reaches, beyond ja_side_strings_test.dart.
// Persian may appear only as the thing being learned: text that is in the app's own learning content
// (assets/content: Persian course, phrases, dialogues, slang / kinaye / proverbs, laws, cooking, culture,
// encyclopedia…), a Persian voice's name, or a 1–3 letter glyph. Anything else in Persian is UI and fails, with the
// exact strings listed. Persian digits never appear on this side.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/learn/learn_sides.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _fa = RegExp(r'[\u0600-\u06ff]');
final _faDigit = RegExp(r'[\u06f0-\u06f9\u0660-\u0669]');
final _kana = RegExp(r'[\u3040-\u30ff]');
const _faVoiceNames = {'هانیه', 'گنجی', 'امیر', 'دلارا', 'فرید'};

/// Every Persian run of the bundled learning content, joined (what may be shown as content on this side).
String _contentBlob() {
  final b = StringBuffer();
  void walk(Object? j) {
    if (j is String) {
      if (_fa.hasMatch(j)) {
        b
        ..write(j)
        ..write('\n');
      }
    } else if (j is List) {
      for (final x in j) {
        walk(x);
      }
    } else if (j is Map) {
      for (final x in j.values) {
        walk(x);
      }
    }
  }

  for (final f in Directory('assets/content').listSync().whereType<File>()) {
    try {
      final raw = f.path.endsWith('.gz') ? utf8.decode(gzip.decode(f.readAsBytesSync())) : f.readAsStringSync();
      walk(jsonDecode(raw));
    } catch (_) {}
  }
  return b.toString();
}

/// Spaces, joiners, direction marks and isolates (RLI…PDI around a quoted Persian phrase), and the brackets a
/// Japanese sentence quotes it with («「آب که…」» is drawn as one cell) do not count.
String _norm(String s) => s.replaceAll(RegExp(r'[\s\u200c\u200f\u200e\u2066-\u2069«»"()（）「」『』]+'), '');

Future<void> _frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

List<String> _texts(WidgetTester t) => [
      for (final w in t.allWidgets)
        if (w is Text)
          w.data ?? w.textSpan?.toPlainText() ?? ''
        else if (w is RichText)
          w.text.toPlainText(),
    ];

void main() {
  late String blob;
  setUpAll(() => blob = _norm(_contentBlob()));

  bool allowed(String s) {
    final t = s.trim();
    if (_faVoiceNames.contains(t) || _kana.hasMatch(t)) return true;
    if (kLearnSideFeatures.any((f) => f.side == 'ja' && f.glyph == t)) return true;
    if (RegExp(r'^[\u0600-\u06ff\u064b-\u0652\s]{1,3}$').hasMatch(_norm(t))) return true;
    // learning content: the Persian text (or each of its lines) is in the bundled content
    final lines = t.split('\n').map(_norm).where((l) => _fa.hasMatch(l));
    return lines.every((l) => blob.contains(l));
  }

  for (final route in [
    '/notifications', '/my-sentence', '/ja/ai', '/course', '/slang', '/kinaye', '/proverbs', '/ja/laws',
    '/ja/learn/culture', '/ja/learn/cooking', '/ja/learn/ency', '/ja/learn/exams', '/ja/learn/alphabet', '/ja/learn/writing',
    '/ja/learn/taarof', '/ja/learn/verbs', '/ja/learn/preps', '/ja/learn/grammar', '/ja/learn/phrases', '/ja/learn/write-quiz',
    '/academy/practice', '/phrasebook', '/grammar', '/dialogues', '/manga',
  ]) {
    testWidgets('$route (Japanese side): Persian only as learning content', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      AppSideController.I.debugSet(AppSide.ja);
      LearnPrefs.side.value = LearnerSide.ja;
      addTearDown(() {
        AppSideController.I.debugSet(AppSide.fa);
        LearnPrefs.side.value = LearnerSide.fa;
      });
      await t.runAsync(() async => buildTestEnv());
      await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
      await _frames(t);
      final texts = _texts(t);
      final bad = texts.where((s) => _fa.hasMatch(s) && !allowed(s)).toSet();
      expect(bad, isEmpty, reason: 'Persian UI on the Japanese side at $route:\n${bad.join('\n')}');
      final digits = texts.where((s) => _faDigit.hasMatch(s) && !allowed(s)).toSet();
      expect(digits, isEmpty, reason: 'Persian digits on the Japanese side at $route:\n${digits.join('\n')}');
      expect(t.takeException(), isNull);
    });
  }
}
