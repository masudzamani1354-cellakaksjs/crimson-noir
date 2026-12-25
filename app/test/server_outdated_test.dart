// An app newer than the deployed Worker: a 404 for a route the app calls is «سرور قدیمی است» (never «درخواست
// نامعتبر»), the /v1/ping version is compared with kMinServerVersion, and Reports/Settings show a banner.
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/connectivity/connectivity_service.dart';
import 'package:crimson_noir/core/server_version.dart';
import 'package:crimson_noir/core/widgets/server_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('404 = outdated server', () {
    test('an old Worker (404 bad_request «چنین مسیری وجود ندارد») → serverOutdated, not badRequest', () {
      final e = classifyResponse(404, {
        'error': {'kind': 'bad_request', 'message_fa': 'چنین مسیری وجود ندارد.', 'message_raw': 'not found'},
      }, endpoint: '/v1/converse');
      expect(e.kind, ApiErrorKind.serverOutdated);
      expect(e.displayFa, isNot(contains('چنین مسیری')));
      expect(e.summaryFa, contains('سرور قدیمی'));
      expect(e.summaryFa, isNot(contains('درخواست نامعتبر')));
      expect(e.displayFixFa, contains('به‌روز'));
    });
    test('a new Worker (404 not_found) and a bare 404 → serverOutdated', () {
      expect(classifyResponse(404, {'error': {'kind': 'not_found'}}).kind, ApiErrorKind.serverOutdated);
      expect(classifyResponse(404, null).kind, ApiErrorKind.serverOutdated);
      expect(classifyResponse(404, 'Not Found').kind, ApiErrorKind.serverOutdated);
    });
    test('a filtering page (HTML 404) is still «server unreachable»; a real 400 is still bad request', () {
      expect(classifyResponse(404, '<html><body>blocked</body></html>').kind, ApiErrorKind.serverUnreachable);
      expect(classifyResponse(400, {'error': {'kind': 'bad_request', 'message_fa': 'متن خالی است'}}).kind, ApiErrorKind.badRequest);
    });
  });

  group('version compare', () {
    test('numeric, not lexical', () {
      expect(compareVersions('1.10.0', '1.9.9'), 1);
      expect(compareVersions('1.2', '1.2.0'), 0);
      expect(compareVersions('1.1.0', '1.2.0'), -1);
      expect(isServerOutdated('1.1.0'), isTrue);
      expect(isServerOutdated(kMinServerVersion), isFalse);
      expect(isServerOutdated('2.0.0'), isFalse);
      expect(isServerOutdated(null), isFalse);
      expect(kMinServerVersion, '1.2.0');
    });
  });

  group('banner', () {
    Widget host(ConnectivityService c) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: ServerVersionBanner(connectivity: c))));

    testWidgets('old ping version → banner; updated server → gone', (tester) async {
      final c = ConnectivityService(deviceOnlineChanges: const Stream.empty(), checkDeviceOnline: () async => true);
      await tester.pumpWidget(host(c));
      expect(find.byKey(const Key('server-outdated-banner')), findsNothing);
      c.reportServerVersion('1.1.0');
      await tester.pump();
      expect(find.byKey(const Key('server-outdated-banner')), findsOneWidget);
      expect(find.textContaining('1.2.0'), findsOneWidget);
      c.reportServerVersion('1.2.0');
      await tester.pump();
      expect(find.byKey(const Key('server-outdated-banner')), findsNothing);
    });

    testWidgets('a 404 from a route (old server without a version) shows the banner too', (tester) async {
      final c = ConnectivityService(deviceOnlineChanges: const Stream.empty(), checkDeviceOnline: () async => true);
      await tester.pumpWidget(host(c));
      c.reportFailure(ApiErrorKind.serverOutdated);
      await tester.pump();
      expect(find.byKey(const Key('server-outdated-banner')), findsOneWidget);
      expect(c.serverOutdated, isTrue);
    });
  });
}
