// RomajiMemo (audit 2026-12-27): a conversion that fails once (engine still starting, isolate restarted) is not
// cached as a failure — the next request for the same line converts again — and the memo drops its oldest line
// instead of clearing everything when full.
// Needs the RomajiMemo LRU in snippets/ja_text_romaji_memo.dart (main's RomajiMemo has no length/maxEntries).
import 'dart:async';

import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';

RomajiResult ok(String r) => RomajiResult(romaji: r, tokens: const [], hasUncertain: false);

void main() {
  late Future<RomajiResult> Function(String) saved;
  setUp(() {
    saved = RomajiMemo.converter;
    RomajiMemo.clear();
  });
  tearDown(() {
    RomajiMemo.converter = saved;
    RomajiMemo.clear();
  });

  test('fails once, then the same line is converted again and the result is cached', () async {
    var calls = 0;
    RomajiMemo.converter = (ja) async {
      calls++;
      if (calls == 1) throw StateError('engine restarting');
      return ok('kyou');
    };
    await expectLater(RomajiMemo.of('今日'), throwsStateError);
    expect(RomajiMemo.length, 0, reason: 'the failure must not stay in the memo');
    expect((await RomajiMemo.of('今日')).romaji, 'kyou');
    expect(calls, 2);
    expect((await RomajiMemo.of('今日')).romaji, 'kyou');
    expect(calls, 2, reason: 'a success is served from the memo');
  });

  test('callers waiting on the same failing conversion share it; the next call retries', () async {
    var calls = 0;
    final gate = Completer<RomajiResult>();
    RomajiMemo.converter = (ja) {
      calls++;
      return calls == 1 ? gate.future : Future.value(ok('ame'));
    };
    final a = RomajiMemo.of('雨'), b = RomajiMemo.of('雨');
    expect(identical(a, b), isTrue);
    gate.completeError(StateError('isolate died'));
    await expectLater(a, throwsStateError);
    await expectLater(b, throwsStateError);
    expect((await RomajiMemo.of('雨')).romaji, 'ame');
    expect(calls, 2);
  });

  test('a late failure of an old conversion does not evict a newer entry for the same line', () async {
    final first = Completer<RomajiResult>();
    var calls = 0;
    RomajiMemo.converter = (ja) {
      calls++;
      return calls == 1 ? first.future : Future.value(ok('new'));
    };
    final old = RomajiMemo.of('猫');
    RomajiMemo.clear(); // e.g. a memory trim while the first conversion is still running
    final fresh = await RomajiMemo.of('猫');
    first.completeError(StateError('late'));
    await expectLater(old, throwsStateError);
    expect(fresh.romaji, 'new');
    expect(RomajiMemo.length, 1);
    expect((await RomajiMemo.of('猫')).romaji, 'new');
    expect(calls, 2);
  });

  test('full memo drops the least recently used line only', () async {
    var calls = 0;
    RomajiMemo.converter = (ja) async {
      calls++;
      return ok(ja);
    };
    for (var i = 0; i < RomajiMemo.maxEntries; i++) {
      await RomajiMemo.of('文$i');
    }
    await RomajiMemo.of('文0'); // touch the oldest: it becomes the newest
    await RomajiMemo.of('新'); // evicts 文1, not everything
    expect(RomajiMemo.length, RomajiMemo.maxEntries);
    final before = calls;
    await RomajiMemo.of('文0');
    await RomajiMemo.of('文2');
    expect(calls, before, reason: '文0 and 文2 are still cached');
    await RomajiMemo.of('文1');
    expect(calls, before + 1, reason: '文1 was the one dropped');
  });
}
