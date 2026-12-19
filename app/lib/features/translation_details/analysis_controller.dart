import 'package:flutter/foundation.dart';

import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';

/// On-demand deep analysis of ONE sentence (/v1/analyze), cached in SQLite.
class SentenceAnalysisController extends ChangeNotifier {
  String? _sentence;
  String? _context;
  AnalysisResult? _result;
  ApiException? _error;
  bool _loading = false;
  bool _fromCache = false;
  int _seq = 0;

  String? get sentence => _sentence;
  AnalysisResult? get result => _result;
  ApiException? get error => _error;
  bool get loading => _loading;
  bool get fromCache => _fromCache;

  Future<void> analyze(String sentence, {String? context, bool force = false}) async {
    final svc = AppServices.I;
    final my = ++_seq;
    _sentence = sentence;
    _context = context;
    _error = null;
    _result = null;
    _fromCache = false;
    _loading = true;
    notifyListeners();
    try {
      if (!force) {
        final cached = await svc.db.cachedAnalysis(sentence, context: context);
        if (cached != null) {
          if (my != _seq) return;
          _result = cached;
          _fromCache = true;
          return;
        }
      }
      final r = await svc.api.analyze(sentence, context: context);
      await svc.db.cacheAnalysis(sentence, context, r);
      if (my != _seq) return;
      _result = r;
    } on ApiException catch (e) {
      if (my != _seq) return;
      _error = e;
    } catch (e) {
      if (my != _seq) return;
      _error = ApiException(ApiErrorKind.unknown, messageRaw: '$e');
    } finally {
      if (my == _seq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> retry() async {
    final s = _sentence;
    if (s != null) await analyze(s, context: _context, force: true);
  }
}
