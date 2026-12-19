import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'api/api_errors.dart';
import 'connectivity/connectivity_service.dart';
import 'models/models.dart';
import 'storage/app_database.dart';

class QueueCompletion {
  QueueCompletion({required this.historyId, required this.request, required this.result});
  final int historyId;
  final TranslateRequest request;
  final TranslationResult result;
}

/// Persistent queue of translations requested while offline / unreachable.
/// Survives app restarts (SQLite) and auto-resumes when the server is reachable again.
class TranslationQueue extends ChangeNotifier {
  TranslationQueue({required this.db, required this.api, this.connectivity}) {
    _sub = connectivity?.onBackOnline.listen((_) => processAll());
  }

  final AppDatabase db;
  final CrimsonApi api;
  final ConnectivityService? connectivity;
  StreamSubscription<void>? _sub;

  final _completed = StreamController<QueueCompletion>.broadcast();
  Stream<QueueCompletion> get completed => _completed.stream;

  List<PendingItem> _items = const [];
  List<PendingItem> get items => _items;
  int get pendingCount => _items.where((i) => i.status != PendingStatus.failed).length;
  int get failedCount => _items.where((i) => i.status == PendingStatus.failed).length;

  bool _running = false;
  bool get isRunning => _running;

  Future<void> init() async {
    await db.resetStuckPending();
    await refresh();
  }

  Future<void> refresh() async {
    _items = await db.pending();
    notifyListeners();
  }

  Future<int> enqueue(TranslateRequest req) async {
    final id = await db.enqueue(req);
    await refresh();
    return id;
  }

  Future<void> remove(int id) async {
    await db.removePending(id);
    await refresh();
  }

  Future<void> retry(int id) async {
    await db.markPending(id, PendingStatus.pending);
    await refresh();
    await processAll();
  }

  /// Sends queued items in order. Returns how many completed.
  /// Stops at the first network/quota/overload problem (no point hammering), keeps the rest queued.
  Future<int> processAll() async {
    if (connectivity != null && !connectivity!.deviceOnline) return 0;
    final cur = _current;
    if (cur != null) {
      // A pass is already running: schedule one more pass after it, so newly queued items go too.
      _rerun = true;
      return cur;
    }
    final f = _processLoop();
    _current = f;
    try {
      return await f;
    } finally {
      _current = null;
    }
  }

  Future<int>? _current;
  bool _rerun = false;

  Future<int> _processLoop() async {
    var total = 0;
    do {
      _rerun = false;
      total += await _processOnce();
    } while (_rerun);
    return total;
  }

  Future<int> _processOnce() async {
    _running = true;
    notifyListeners();
    var done = 0;
    try {
      final items = await db.pending();
      for (final item in items) {
        if (item.status == PendingStatus.failed) continue;
        await db.markPending(item.id, PendingStatus.sending, incrementAttempts: true);
        try {
          final res = await api.translate(item.request);
          final hid = await db.addHistory(res, mode: item.request.mode);
          await db.removePending(item.id);
          done++;
          connectivity?.reportSuccess();
          _completed.add(QueueCompletion(historyId: hid, request: item.request, result: res));
        } on ApiException catch (e) {
          final stop =
              e.kind.isNetwork ||
              e.kind == ApiErrorKind.quotaExhausted ||
              e.kind == ApiErrorKind.modelOverloaded ||
              e.kind == ApiErrorKind.upstreamUnreachable ||
              e.kind == ApiErrorKind.notConfigured ||
              e.kind == ApiErrorKind.unauthorized ||
              e.kind == ApiErrorKind.noKey;
          await db.markPending(item.id, stop ? PendingStatus.pending : PendingStatus.failed, errorKind: e.kind.code);
          if (stop) break;
        } catch (e) {
          await db.markPending(item.id, PendingStatus.failed, errorKind: ApiErrorKind.unknown.code);
        }
      }
    } finally {
      _running = false;
      await refresh();
    }
    return done;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _completed.close();
    super.dispose();
  }
}
