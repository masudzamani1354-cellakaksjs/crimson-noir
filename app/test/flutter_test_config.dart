// Runs before every test file in test/. The unit tests describe the phone app (Android) but run on a Linux or
// Windows host, so the app's platform choices follow Android here; desktop tests opt back in to the real host
// (test/desktop_layout_test.dart sets debugHostOs = null).
import 'dart:async';

import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/platform/desktop.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugHostOs = 'android';
  // tests start on the Persian-speaker side with the first-run side picker already answered (app_side_test.dart
  // covers the picker and the Japanese-speaker side)
  AppSideController.I.debugSet(AppSide.fa, chosen: true);
  await testMain();
}
