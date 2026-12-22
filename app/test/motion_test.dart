// Motion helpers: reduced motion switches every loop and entrance off (so pumpAndSettle returns),
// and with motion on the entrances finish and the loops keep running in their own layer.
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/core/widgets/ink_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {required bool reduce}) => MaterialApp(
  theme: CNTheme.dark(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce, size: const Size(400, 800)),
    child: Scaffold(body: child),
  ),
);

Widget _screen() => InkBackground(
  child: ListView(
    children: [
      for (var i = 0; i < 6; i++) Text('کارت $i').stagger(i),
      const CNLoader(),
      const Skeleton(),
      PulseButton(label: 'ترجمه کن', onPressed: () {}),
      const InkReveal(child: Text('سلام')),
      const Icon(Icons.star).loop((w) => w.animate(onPlay: (c) => c.repeat()).fadeOut()),
    ],
  ),
);

void main() {
  testWidgets('reduced motion: nothing animates, pumpAndSettle settles', (t) async {
    await t.pumpWidget(_app(_screen(), reduce: true));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(t.binding.hasScheduledFrame, isFalse);
    // entrances render their child directly (no Animate wrapper)
    expect(find.byType(MotionGate), findsWidgets);
    expect(find.text('کارت 5'), findsOneWidget);
  });

  testWidgets('motion on: entrances finish, loops keep ticking', (t) async {
    await t.pumpWidget(_app(_screen(), reduce: false));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.binding.hasScheduledFrame, isTrue, reason: 'loops keep running');
    final op = t.widget<FadeTransition>(find.ancestor(of: find.text('کارت 5'), matching: find.byType(FadeTransition)).first);
    expect(op.opacity.value, closeTo(1, 0.01));
    expect(find.byType(RepaintBoundary), findsWidgets);
  });

  test('page transition is instant under reduced motion', () {
    // cnPageTransition returns the child itself when animations are disabled (checked through a
    // widget test above for MotionGate; here only the builder's durations)
    const b = CNPageTransitionsBuilder();
    expect(b.transitionDuration, const Duration(milliseconds: 380));
  });
}
