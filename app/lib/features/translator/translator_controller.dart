import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/mode/app_side.dart';

enum TranslateState { idle, loading, done, error, queued }

/// State of one translator surface (standard translator or manga mode).
/// Input is persisted as a draft on every change so it is never lost.
class TranslatorController extends ChangeNotifier {
  TranslatorController({required this.screen, this.mode = 'standard'}) {
    final s = AppServices.I.settings;
    input.text = s.draft(screen);
    _direction = TranslateDirection.fromCode(s.direction);
    _register = s.register;
    _wantLiteral = s.wantLiteral;
    input.addListener(_onInput);
  }

  static TranslatorController? _standard;
  static TranslatorController? _manga;
  static TranslatorController get standard => _standard ??= TranslatorController(screen: 'translator');
  static TranslatorController get manga => _manga ??= TranslatorController(screen: 'manga', mode: 'manga');

  /// For tests.
  static void resetShared() {
    _standard = null;
    _manga = null;
  }

  final String screen;
  final String mode;
  final TextEditingController input = TextEditingController();

  TranslateDirection _direction = TranslateDirection.auto;
  String _register = 'formal';
  bool _wantLiteral = false;
  TranslateState _state = TranslateState.idle;
  TranslationResult? _result;
  int? _historyId;
  ApiException? _error;
  String? _queuedMessage;
  CancelToken? _cancel;
  Timer? _draftDebounce;
  DateTime? _startedAt;

  TranslateDirection get direction => _direction;
  String get register => _register;
  bool get wantLiteral => _wantLiteral;
  TranslateState get state => _state;
  TranslationResult? get result => _result;
  int? get historyId => _historyId;
  ApiException? get error => _error;
  String? get queuedMessage => _queuedMessage;
  bool get isLoading => _state == TranslateState.loading;
  DateTime? get startedAt => _startedAt;

  /// FA→JA options (register) are relevant when the direction is fa-ja, or auto with Persian input.
  bool get showRegister => _direction == TranslateDirection.faJa || (_direction == TranslateDirection.auto && looksPersian(input.text));

  static bool looksPersian(String t) {
    final fa = RegExp(r'[\u0600-\u06FF]').allMatches(t).length;
    final ja = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').allMatches(t).length;
    return fa > ja && fa > 0;
  }

  String? _lastText;

  void _onInput() {
    // the controller also notifies on every cursor move / selection change: only a new text matters here (it
    // rebuilt the whole translator page, result included, on each tap in the box)
    if (input.text == _lastText) return;
    _lastText = input.text;
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 400), () {
      AppServices.I.settings.saveDraft(screen, input.text);
    });
    notifyListeners();
  }

  void setDirection(TranslateDirection d) {
    _direction = d;
    AppServices.I.settings.setDirection(d.code);
    notifyListeners();
  }

  void setRegister(String r) {
    _register = r;
    AppServices.I.settings.setRegister(r);
    notifyListeners();
  }

  void setWantLiteral(bool v) {
    _wantLiteral = v;
    AppServices.I.settings.setWantLiteral(v);
    notifyListeners();
  }

  void setInput(String text) {
    input.text = text;
    AppServices.I.settings.saveDraft(screen, text);
  }

  void clearInput() {
    input.clear();
    AppServices.I.settings.saveDraft(screen, '');
    if (_state != TranslateState.loading) {
      _state = TranslateState.idle;
      _error = null;
      _queuedMessage = null;
    }
    notifyListeners();
  }

  /// Use the translation as the new input and flip the direction.
  void swap() {
    final r = _result;
    if (r == null) return;
    final faToJa = r.isFaToJa;
    final newText = faToJa ? r.japanese : (r.translationNatural ?? '');
    if (newText.trim().isEmpty) return;
    setInput(newText);
    setDirection(faToJa ? TranslateDirection.jaFa : TranslateDirection.faJa);
    _result = null;
    _historyId = null;
    _state = TranslateState.idle;
    notifyListeners();
  }

  TranslateRequest buildRequest() => TranslateRequest(
    text: input.text.trim(),
    direction: _direction,
    mode: mode,
    register: showRegister ? _register : null,
    wantLiteral: _wantLiteral,
  );

  /// Shows a result loaded from history.
  void showStored(TranslationResult r, int historyId) {
    _result = r;
    _historyId = historyId;
    _state = TranslateState.done;
    notifyListeners();
  }

  Future<void> translate() async {
    final text = input.text.trim();
    if (text.isEmpty || _state == TranslateState.loading) return;
    final svc = AppServices.I;
    final req = buildRequest();
    // Make sure the draft is on disk before any network activity.
    await svc.settings.saveDraft(screen, input.text);

    _error = null;
    _queuedMessage = null;

    if (!svc.connectivity.deviceOnline) {
      await _queue(req, ApiErrorKind.offline);
      return;
    }

    _state = TranslateState.loading;
    _startedAt = DateTime.now();
    _cancel = CancelToken();
    notifyListeners();
    try {
      final r = await svc.api.translate(req, cancelToken: _cancel);
      _result = r;
      _historyId = await svc.db.addHistory(r, mode: mode);
      _state = TranslateState.done;
      Haptics.light();
      // The server is reachable: flush anything waiting in the queue.
      unawaited(svc.queue.processAll());
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.cancelled) {
        _state = _result == null ? TranslateState.idle : TranslateState.done;
      } else if (e.kind.isNetwork) {
        await _queue(req, e.kind);
        return;
      } else {
        _error = e;
        _state = TranslateState.error;
        Haptics.heavy();
      }
    } catch (e) {
      _error = ApiException(ApiErrorKind.unknown, messageRaw: '$e');
      _state = TranslateState.error;
    } finally {
      _cancel = null;
      notifyListeners();
    }
  }

  Future<void> _queue(TranslateRequest req, ApiErrorKind why) async {
    await AppServices.I.queue.enqueue(req);
    _state = TranslateState.queued;
    _error = ApiException(why);
    _queuedMessage = why == ApiErrorKind.offline
        ? trp('اینترنت قطع است. متن شما ذخیره شد و در صف ترجمه قرار گرفت؛ به‌محض وصل شدن، خودکار ترجمه می‌شود.', 'インターネットが切れています。文は保存して翻訳《ほんやく》待ちに入れました。つながったらすぐ自動で訳します。')
        : why == ApiErrorKind.timeout
        ? trp('پاسخ سرور دیر رسید. درخواست در صف ماند و به‌محض برقراری اتصال پایدار دوباره ارسال می‌شود.', 'サーバーの返事がおそれました。翻訳《ほんやく》待ちに残して、接続が安定したらもう一度送ります。')
        : trp('سرور در دسترس نیست (احتمالاً فیلترشکن خاموش است یا قطع شده). متن شما در صف ماند و پس از اتصال خودکار ترجمه می‌شود.', 'サーバーにつながりません（VPNが切れているかもしれません）。文は翻訳《ほんやく》待ちに残して、つながったら自動で訳します。');
    Haptics.medium();
    notifyListeners();
  }

  void cancel() {
    _cancel?.cancel('user');
  }

  @override
  void dispose() {
    _draftDebounce?.cancel();
    input.dispose();
    super.dispose();
  }
}
