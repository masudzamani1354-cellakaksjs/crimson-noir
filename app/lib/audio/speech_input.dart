// Speech input for «مکالمه»: the phone's OWN speech recognizer (Android SpeechRecognizer via speech_to_text)
// turns voice into text on the phone; only that TEXT goes to /v1/converse. Gemini never hears the voice
// unless the user turns on the optional fallback (VoicePrefs.sttGeminiFallback, OFF by default) and the phone
// has no recognizer for that language.
//
// preferOffline: the first attempt asks for on-device recognition; when the phone has no offline pack for the
// language, the same recognizer is used in its normal (online) mode.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/platform/desktop.dart';
import 'asr/tinyasr_speech_input.dart';
import '../core/mode/app_side.dart';

/// Locale ids the app asks the recognizer for.
const Map<String, String> sttLocales = {'ja': 'ja_JP', 'fa': 'fa_IR', 'en': 'en_US'};

/// Short Persian help shown when the phone cannot recognize a language (most often Japanese).
String sttInstallHintFa(String lang) {
  final name = switch (lang) {
    'ja' => tr('ژاپنی (日本語)', '日本語'),
    'en' => tr('انگلیسی', '英語'),
    _ => tr('فارسی', 'ペルシア語'),
  };
  if (hostOs == 'windows') {
    return tr('ویندوز برای $name تشخیص گفتار ندارد. برای نصب:\n'
        '۱) Settings ← Time & language ← Language & region ← زبان را اضافه کنید.\n'
        '۲) در Language options همان زبان، «Speech» را نصب کنید.\n'
        'یا تا آن موقع بنویسید. (در تنظیمات صدا می‌توانید «تبدیل صدا با Gemini» را هم روشن کنید.)', 'Windows に $name の音声認識がありません。入れ方：\n1) Settings → Time & language → Language & region → 言語を追加します。\n2) その言語の Language options で「Speech」を入れます。\nそれまでは文字で書いてください。（声の設定で「Gemini で声を文字にする」をオンにすることもできます。）');
  }
  if (hostOs == 'linux' && lang == 'en') {
    return tr('در لینوکس تشخیص گفتار آفلاین فقط برای فارسی و ژاپنی هست؛ انگلیسی را بنویسید.', 'Linux のオフライン音声認識はペルシア語と日本語だけです。英語は文字で書いてください。');
  }
  if (hostOs == 'linux') {
    return tr('تشخیص گفتار $name روی این دستگاه هنوز آماده نیست. لینوکس تشخیص گفتار سیستمی ندارد؛ برنامه آن را با TinyASR $onDeviceFa انجام می‌دهد: '
        'یک بار «تشخیص گفتار آفلاین» را از «بسته‌های دانلودی» دانلود کنید (صدای شما از دستگاه بیرون نمی‌رود). تا آن موقع بنویسید.',
        'このパソコンでは、まだ $name の音声認識の準備ができていません。Linux にはシステムの音声認識がないので、アプリが TinyASR でパソコンの中で文字にします。'
        '「ダウンロード」の画面から「オフライン音声認識」を一度入れてください（声はパソコンの外に出ません）。それまでは文字で書いてください。');
  }
  return trp('گوشی شما برای $name تشخیص گفتار ندارد. برای نصب بسته‌ی آفلاین:\n'
      '۱) برنامه‌ی Google یا Gboard را به‌روز کنید.\n'
      '۲) تنظیمات گوشی ← سیستم ← زبان‌ها و ورودی ← صفحه‌کلید روی صفحه ← Gboard ← تایپ صوتی.\n'
      '۳) «تشخیص گفتار آفلاین» (Offline speech recognition) ← «همه» ← $name را دانلود کنید.\n'
      'یا تا آن موقع بنویسید. (در تنظیمات صدا می‌توانید «تبدیل صدا با Gemini» را هم روشن کنید.)', 'このスマホには $name の音声認識がありません。オフライン用のデータの入れ方：\n1) Google アプリか Gboard を新しくします。\n2) 端末《たんまつ》の設定 → システム → 言語と入力 → 画面キーボード → Gboard → 音声入力。\n3)「オフラインの音声認識」→「すべて」→ $name をダウンロードします。\nそれまでは文字で書いてください。（声の設定で「Gemini で声を文字にする」をオンにすることもできます。）');
}

/// The recognizer this platform uses by default: TinyASR on the computer for Linux (no system recognizer there),
/// the system recognizer (Android SpeechRecognizer, Windows speech) elsewhere.
SpeechInput get defaultSpeechInput => hostOs == 'linux' ? TinyAsrSpeechInput.I : DeviceSpeechInput.I;

enum SttOutcome { text, cancelled, unavailable, noPermission, error }

class SttResult {
  const SttResult(this.outcome, {this.text = '', this.onDevice = false, this.error});
  final SttOutcome outcome;
  final String text;
  final bool onDevice;
  final String? error;
}

/// What the conversation screen needs from a recognizer (a fake implements it in tests).
abstract class SpeechInput {
  /// True when the phone has a recognizer that lists [lang] (fa | ja | en).
  Future<bool> supports(String lang);

  /// Listens once until the speaker pauses (or [stop]); [onPartial] gets the words as they come.
  Future<SttResult> listen(String lang, {void Function(String)? onPartial});
  Future<void> stop();
  bool get listening;
}

class DeviceSpeechInput implements SpeechInput {
  DeviceSpeechInput([SpeechToText? stt]) : _stt = stt ?? SpeechToText();
  final SpeechToText _stt;
  bool _ready = false;
  bool _permissionDenied = false;
  List<String>? _locales;
  Completer<SttResult>? _pending;
  String _last = '';
  bool _onDevice = false;
  String? _lastError;

  static DeviceSpeechInput? _instance;
  static DeviceSpeechInput get I => _instance ??= DeviceSpeechInput();

  Future<bool> _init() async {
    if (_ready) return true;
    try {
      _ready = await _stt.initialize(onError: _onError, onStatus: _onStatus, finalTimeout: const Duration(milliseconds: 1500));
    } catch (e) {
      debugPrint('stt init: $e');
      _ready = false;
    }
    if (!_ready) {
      try {
        _permissionDenied = !(await _stt.hasPermission);
      } catch (_) {
        _permissionDenied = false; // no recognizer plugin on this platform (Linux)
      }
    }
    return _ready;
  }

  @override
  Future<bool> supports(String lang) async {
    if (!await _init()) return false;
    _locales ??= (await _stt.locales()).map((l) => l.localeId.replaceAll('-', '_').toLowerCase()).toList();
    final want = sttLocales[lang]!.toLowerCase();
    final prefix = want.split('_').first;
    // Some recognizers do not list locales at all; then try and let the listen attempt decide.
    return _locales!.isEmpty || _locales!.any((l) => l == want || l.startsWith('${prefix}_') || l == prefix);
  }

  @override
  bool get listening => _stt.isListening;

  void _onError(SpeechRecognitionError e) {
    _lastError = e.errorMsg;
    final p = _pending;
    if (p == null || p.isCompleted) return;
    if (_last.isNotEmpty) {
      p.complete(SttResult(SttOutcome.text, text: _last, onDevice: _onDevice));
    } else if (e.errorMsg == 'error_no_match' || e.errorMsg == 'error_speech_timeout') {
      p.complete(const SttResult(SttOutcome.cancelled));
    } else {
      p.complete(SttResult(SttOutcome.error, error: e.errorMsg));
    }
  }

  void _onStatus(String s) {
    final p = _pending;
    if (p == null || p.isCompleted) return;
    if (s == SpeechToText.doneStatus && _last.isNotEmpty) p.complete(SttResult(SttOutcome.text, text: _last, onDevice: _onDevice));
  }

  Future<SttResult> _once(String lang, bool onDevice, void Function(String)? onPartial) async {
    _pending = Completer<SttResult>();
    _last = '';
    _onDevice = onDevice;
    final done = _pending!;
    await _stt.listen(
      onResult: (SpeechRecognitionResult r) {
        _last = r.recognizedWords;
        onPartial?.call(_last);
        if (r.finalResult && !done.isCompleted) done.complete(SttResult(SttOutcome.text, text: _last, onDevice: onDevice));
      },
      listenOptions: SpeechListenOptions(
        localeId: sttLocales[lang],
        onDevice: onDevice,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 3),
      ),
    );
    return done.future.timeout(const Duration(seconds: 50), onTimeout: () => _last.isNotEmpty ? SttResult(SttOutcome.text, text: _last, onDevice: onDevice) : const SttResult(SttOutcome.cancelled));
  }

  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async {
    if (!await _init()) return SttResult(_permissionDenied ? SttOutcome.noPermission : SttOutcome.unavailable);
    if (!await supports(lang)) return const SttResult(SttOutcome.unavailable);
    // preferOffline: on-device first; no offline pack (or no on-device support) → the recognizer's normal mode.
    var r = await _once(lang, true, onPartial);
    if (r.outcome == SttOutcome.error) {
      r = await _once(lang, false, onPartial);
    }
    if (r.outcome == SttOutcome.error && const {'error_language_not_supported', 'error_language_unavailable'}.contains(r.error ?? _lastError)) {
      return const SttResult(SttOutcome.unavailable);
    }
    return r;
  }

  @override
  Future<void> stop() async {
    await _stt.stop();
  }
}
