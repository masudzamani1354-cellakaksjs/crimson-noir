// Host side of the performance tour (integration_test/perf_tour_test.dart): writes the tour's report
// (binding.reportData) to $CN_PERF_OUT, default build/perf_report.json.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 40),
  responseDataCallback: (Map<String, dynamic>? data) async {
    final out = File(Platform.environment['CN_PERF_OUT'] ?? 'build/perf_report.json');
    out.parent.createSync(recursive: true);
    out.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data ?? const {}));
    stdout.writeln('perf report written to ${out.path}');
  },
);
