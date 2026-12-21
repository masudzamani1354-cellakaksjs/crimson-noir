// «بسته‌های دانلودی»: pack data is complete, per-pack install/delete, and «دانلود همه» runs packs concurrently.
import 'dart:async';

import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/features/packs/packs_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeBackend implements PackBackend {
  final Set<String> have = {};
  final Map<String, Completer<void>> gates = {};
  int concurrent = 0, maxConcurrent = 0;
  bool gated = false;

  @override
  Future<bool> installed(PackFile f) async => have.contains(f.name);
  @override
  Future<void> fetch(PackFile f, void Function(double) progress) async {
    concurrent++;
    if (concurrent > maxConcurrent) maxConcurrent = concurrent;
    progress(0.5);
    if (gated) await (gates[f.name] = Completer<void>()).future;
    have.add(f.name);
    progress(1);
    concurrent--;
  }

  @override
  Future<void> remove(PackFile f) async => have.remove(f.name);
}

const _extra = DownloadPack(id: 'extra', titleFa: 'صدای اضافه‌ی گرامر', descFa: 'آزمایشی', files: [
  PackFile(kind: PackFileKind.vvm, name: 'x.vvm', url: 'https://example.invalid/x.vvm', bytes: 1000, sha256: ''),
]);

void main() {
  test('voice pack = Open JTalk dictionary + 0.vvm + 15.vvm with sizes and SHA256', () {
    final p = packById(voicePackId)!;
    expect(p.files.map((f) => f.name), ['open_jtalk_dic_utf_8-1.11.tar.gz', '0.vvm', '15.vvm']);
    for (final f in p.files) {
      expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(f.url, startsWith('https://github.com/'));
      expect(f.bytes, greaterThan(1000000));
    }
    expect(p.bytes, 23646843 + 59308488 + 67265793);
  });

  test('install / delete one pack; installed only when every file is present', () async {
    final b = FakeBackend();
    final m = PackManager(backend: b);
    await m.refresh();
    final p = packById(voicePackId)!;
    expect(m.state(p), PackState.notInstalled);
    b.have.add('0.vvm'); // partial
    await m.refresh();
    expect(m.state(p), PackState.notInstalled);
    await m.install(p);
    expect(m.state(p), PackState.installed);
    await m.remove(p);
    expect(m.state(p), PackState.notInstalled);
  });

  testWidgets('screen: «دانلود همه» downloads all pending packs at once with one progress bar', (tester) async {
    final b = FakeBackend()..gated = true;
    final m = PackManager(backend: b, packs: [packById(voicePackId)!, _extra]);
    PackManager.instance = m;
    await tester.pumpWidget(MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: PacksScreen(mobileCheck: () async => false)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('صدای آفلاین ژاپنی'), findsOneWidget);
    expect(find.text('دانلود نشده'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('packs-download-all')));
    await tester.pump();
    await tester.pump();
    expect(b.maxConcurrent, 2); // both packs in flight together
    expect(find.byKey(const Key('packs-combined-progress')), findsOneWidget);
    expect(find.textContaining('در حال دانلود'), findsWidgets);
    // finish every file
    for (var i = 0; i < 6; i++) {
      for (final g in b.gates.values) {
        if (!g.isCompleted) g.complete();
      }
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('نصب شده'), findsNWidgets(2));
    expect(find.byKey(const Key('packs-combined-progress')), findsNothing);
  });
}
