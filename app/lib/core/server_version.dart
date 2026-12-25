// Which backend version this app needs. The Worker reports its version on GET /v1/ping
// (backend/src/config.ts VERSION); an older server lacks endpoints the app calls (1.2.0 added /v1/converse,
// /v1/readings and /v1/tts), so Reports and Settings show a banner asking to update the server.

/// Oldest server version that has every endpoint this build calls.
const String kMinServerVersion = '1.2.0';

/// Compares dotted versions numerically ("1.10.0" > "1.9.3"); missing parts count as 0, junk as 0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [for (final p in v.trim().split(RegExp(r'[.+-]')).take(3)) int.tryParse(p) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// True when [serverVersion] is known and older than [kMinServerVersion] (unknown = not judged).
bool isServerOutdated(String? serverVersion, {String min = kMinServerVersion}) {
  if (serverVersion == null || serverVersion.trim().isEmpty) return false;
  return compareVersions(serverVersion, min) < 0;
}
