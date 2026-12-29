import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'screens_smoke_test.dart' show boot, frames;

HealthReport sampleHealth() => HealthReport.fromJson({
  'overall': 'ok',
  'providers': [
    {
      'id': 'gemini-4-hydrogen',
      'model': 'gemini-4-hydrogen',
      'label_fa': 'Hydrogen',
      'status': 'ok',
      'scarce': true,
      'probed': false,
      'quota': {'used_today': 12, 'est_limit': 20},
    },
    {
      'id': 'gemini-3.1-flash-lite',
      'model': 'gemini-3.1-flash-lite',
      'label_fa': '3.1 Flash-Lite',
      'status': 'ok',
      'latency_ms': 900,
      'quota': {'used_today': 140, 'est_limit': 500},
    },
  ],
});

void main() {
  setUp(TranslatorController.resetShared);

  test('model labels, per-model usage text and models used per translation', () {
    final h = sampleHealth();
    expect(h.providers.first.labelFa, 'Hydrogen');
    expect(h.providers.first.quota.usageFa, '۱۲/۲۰');
    expect(h.providers.first.scarce, isTrue);
    expect(h.providers.first.probed, isFalse);

    final one = TranslationResult.fromJson({
      ...sampleResultJson('こんにちは'),
      'provider': {'id': 'gemini', 'model': 'gemini-3.1-flash-lite', 'label_fa': '3.1 Flash-Lite'},
      'providers_used': {'gemini-3.1-flash-lite': 1},
    });
    expect(one.modelsLabelFa, '3.1 Flash-Lite');

    final mixed = TranslationResult.fromJson({
      ...sampleResultJson('こんにちは'),
      'provider': {'id': 'gemini', 'model': 'gemini-3.1-flash-lite'},
      'providers_used': {'gemini-3.1-flash-lite': 2, 'gemma-4-31b-it': 1},
    });
    expect(mixed.modelsLabelFa, '3.1 Flash-Lite ×۲، Gemma 4 31B ×۱');
    // old cached results without label_fa still get a readable name
    expect(TranslationResult.fromJson(sampleResultJson('x')).modelsLabelFa, '3.1 Flash-Lite');
    expect(modelLabelFa('some-new-model'), 'some-new-model');
  });

  testWidgets('reports shows per-model counts like «Hydrogen ۱۲/۲۰»', (tester) async {
    final env = await boot(tester, '/reports', seed: (e) async => e.api.healthReport = sampleHealth());
    await frames(tester, 10);
    expect(env.api.healthReport, isNotNull);
    expect(find.byKey(const Key('per-model-usage')), findsOneWidget);
    expect(find.text('Hydrogen  ۱۲/۲۰'), findsOneWidget);
    expect(find.text('3.1 Flash-Lite  ۱۴۰/۵۰۰'), findsOneWidget);
  });

  testWidgets('settings → advanced: load the order, enable 3.8 Flash, save to the server', (tester) async {
    final env = await boot(tester, '/settings');
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const Key('advanced-models')), 300, scrollable: scrollable);
    // the settings list grew (course age row): bring the tile to the middle so its centre is on screen
    await Scrollable.ensureVisible(tester.element(find.byKey(const Key('advanced-models'))), alignment: 0.5);
    await frames(tester, 4);
    await tester.tap(find.byKey(const Key('advanced-models')));
    await frames(tester, 6);
    await tester.scrollUntilVisible(find.byKey(const Key('router-load')), 200, scrollable: scrollable);
    await tester.tap(find.byKey(const Key('router-load')));
    await frames(tester, 6);
    expect(find.text('3.1 Flash-Lite'), findsWidgets);
    expect(find.text('Hydrogen'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('router-switch-gemini-3.8-flash')), 200, scrollable: scrollable);
    await tester.tap(find.byKey(const Key('router-switch-gemini-3.8-flash')));
    await frames(tester, 4);
    await tester.scrollUntilVisible(find.byKey(const Key('router-save')), 200, scrollable: scrollable);
    await tester.tap(find.byKey(const Key('router-save')));
    await frames(tester, 6);
    expect(env.api.routerWrites, hasLength(1));
    expect(env.api.routerWrites.single, ['gemini-3.1-flash-lite', 'gemma-4-31b-it', 'gemini-3.5-flash-lite', 'gemini-3.8-flash']);
  });
}
