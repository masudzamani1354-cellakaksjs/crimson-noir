import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../api/api_errors.dart';
import '../server_version.dart';
import '../mode/app_side.dart';

enum ServerReach { unknown, checking, ok, unreachable }

enum NetLevel { offline, unreachable, checking, online }

/// Tracks device connectivity (interfaces up, incl. VPN) and whether our server answers /v1/ping.
class ConnectivityService extends ChangeNotifier {
  ConnectivityService({
    Stream<bool>? deviceOnlineChanges,
    Future<bool> Function()? checkDeviceOnline,
    this.pingInterval = const Duration(seconds: 60),
  }) : _changes = deviceOnlineChanges,
       _check = checkDeviceOnline;

  Stream<bool>? _changes;
  Future<bool> Function()? _check;
  final Duration pingInterval;

  /// Set after construction (the API client needs this service, and pinging needs the client).
  Future<bool> Function()? pinger;

  bool _deviceOnline = true;
  ServerReach _server = ServerReach.unknown;
  ApiErrorKind? _lastKind;
  DateTime? _lastCheck;
  int? _latencyMs;
  String? _serverVersion;
  bool _routeMissing = false;
  StreamSubscription<bool>? _sub;
  Timer? _timer;
  final _backOnline = StreamController<void>.broadcast();

  bool get deviceOnline => _deviceOnline;
  ServerReach get server => _server;
  ApiErrorKind? get lastKind => _lastKind;
  DateTime? get lastCheck => _lastCheck;
  int? get latencyMs => _latencyMs;

  /// Version the server reported on its last /v1/ping (null until it answered).
  String? get serverVersion => _serverVersion;

  /// The server is older than this app needs: its ping version is below [kMinServerVersion], or it answered
  /// 404 for an endpoint the app calls (an old Worker that never reported its version).
  bool get serverOutdated => isServerOutdated(_serverVersion) || (_routeMissing && (_serverVersion == null || isServerOutdated(_serverVersion)));

  /// Called with the version from each successful /v1/ping.
  void reportServerVersion(String? v) {
    if (v == _serverVersion) return;
    _serverVersion = v;
    if (v != null && !isServerOutdated(v)) _routeMissing = false;
    notifyListeners();
  }

  /// Fires when the device goes from offline to online, or the server becomes reachable again.
  Stream<void> get onBackOnline => _backOnline.stream;

  NetLevel get level {
    if (!_deviceOnline) return NetLevel.offline;
    switch (_server) {
      case ServerReach.ok:
        return NetLevel.online;
      case ServerReach.unreachable:
        return NetLevel.unreachable;
      case ServerReach.checking:
      case ServerReach.unknown:
        return NetLevel.checking;
    }
  }

  String get labelFa {
    switch (level) {
      case NetLevel.offline:
        return tr('آفلاین', 'オフライン');
      case NetLevel.unreachable:
        return tr('سرور در دسترس نیست', 'サーバーにつながりません');
      case NetLevel.checking:
        return tr('در حال بررسی', '確認中');
      case NetLevel.online:
        return tr('متصل', '接続中');
    }
  }

  Future<void> start() async {
    if (_changes == null || _check == null) {
      final c = Connectivity();
      _changes ??= c.onConnectivityChanged.map(_anyUp);
      _check ??= () async => _anyUp(await c.checkConnectivity());
    }
    _deviceOnline = await guardedConnectivity(_check!) ?? true;
    notifyListeners();
    // Linux: connectivity_plus asks NetworkManager over D-Bus when the stream is first listened to, from an async
    // callback whose failure (no NetworkManager: minimal desktops, containers, CI) is not delivered to the stream but
    // thrown as an uncaught error. Listening inside a guarded zone catches it; the server ping still tells online
    // from offline.
    runZonedGuarded(() {
      _sub = _changes!.listen(_onDeviceChange, onError: (Object _) {});
    }, (e, _) => debugPrint('connectivity: device network state unavailable ($e); relying on the server ping'));
    _timer = Timer.periodic(pingInterval, (_) => checkServer());
    unawaited(checkServer());
  }

  static bool _anyUp(List<ConnectivityResult> r) => r.any((e) => e != ConnectivityResult.none);

  void _onDeviceChange(bool up) {
    final was = _deviceOnline;
    _deviceOnline = up;
    if (!up) {
      _server = ServerReach.unknown;
      _lastKind = ApiErrorKind.offline;
    }
    notifyListeners();
    if (up && !was) {
      // Interfaces come up a moment before traffic flows (esp. VPN); give it a beat.
      Future<void>.delayed(const Duration(milliseconds: 1500), () async {
        await checkServer();
      });
    }
  }

  /// Pings the server; returns true when it answered.
  Future<bool> checkServer() async {
    if (!_deviceOnline) {
      _server = ServerReach.unknown;
      notifyListeners();
      return false;
    }
    final p = pinger;
    if (p == null) return false;
    final prev = _server;
    if (_server != ServerReach.ok) {
      _server = ServerReach.checking;
      notifyListeners();
    }
    final sw = Stopwatch()..start();
    bool ok;
    try {
      ok = await p();
    } catch (_) {
      ok = false;
    }
    sw.stop();
    _lastCheck = DateTime.now();
    if (ok) {
      _latencyMs = sw.elapsedMilliseconds;
      _lastKind = null;
    }
    _setServer(ok ? ServerReach.ok : ServerReach.unreachable, prev);
    return ok;
  }

  /// Hooks for the API client so the indicator reacts to real traffic, not only pings.
  void reportSuccess() => _setServer(ServerReach.ok, _server);

  void reportFailure(ApiErrorKind kind) {
    _lastKind = kind;
    if (kind == ApiErrorKind.serverOutdated && !_routeMissing) {
      _routeMissing = true;
      notifyListeners();
    }
    if (kind == ApiErrorKind.serverUnreachable) {
      _setServer(ServerReach.unreachable, _server);
    } else if (kind == ApiErrorKind.offline) {
      notifyListeners();
    }
  }

  void _setServer(ServerReach s, ServerReach prev) {
    _server = s;
    notifyListeners();
    if (s == ServerReach.ok && prev != ServerReach.ok) {
      _backOnline.add(null);
    }
  }

  /// For tests: simulate a device connectivity change.
  @visibleForTesting
  void debugSetDeviceOnline(bool up) => _onDeviceChange(up);

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    _backOnline.close();
    super.dispose();
  }
}

/// Runs a connectivity_plus call so that its failure can never escape as an uncaught error. On Linux the plugin asks
/// NetworkManager over the system D-Bus, and without one (containers, CI, minimal systems, WSL) the error is thrown from
/// an async callback that `await` + try/catch does not see. Null when it failed or took longer than [timeout].
Future<T?> guardedConnectivity<T>(Future<T> Function() call, {Duration timeout = const Duration(seconds: 4)}) {
  final done = Completer<T?>();
  runZonedGuarded(() async {
    try {
      final v = await call();
      if (!done.isCompleted) done.complete(v);
    } catch (_) {
      if (!done.isCompleted) done.complete(null);
    }
  }, (e, _) {
    debugPrint('connectivity: device network state unavailable ($e)');
    if (!done.isCompleted) done.complete(null);
  });
  return done.future.timeout(timeout, onTimeout: () => null);
}
