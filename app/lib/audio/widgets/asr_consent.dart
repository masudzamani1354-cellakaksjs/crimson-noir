// Consent before the offline speech recognizer (TinyASR, Linux) downloads: what it is, how big, where it comes from,
// and that the voice never leaves the computer. Shown from the microphone (TinyAsrSpeechInput.askDownload) and from
// «بسته‌های دانلودی». Nothing downloads without «دانلود».
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/router.dart' show rootNavigatorKey;
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart' show faDigits;
import '../../core/widgets/ruby_label.dart';
import '../asr/asr_models.dart';
import '../packs.dart';

String _mb(int bytes) {
  final s = (bytes / (1024 * 1024)).toStringAsFixed(1);
  return tr('${faDigits(s).replaceAll('.', '٫')} مگابایت', '$s MB');
}

/// Download size of the recognizer for [lang] (model + VAD).
int asrDownloadBytes(String lang) => (asrModels[lang]?.bytes ?? 0) + asrVad.bytes;

Future<bool> confirmAsrDownload(BuildContext context, String lang) async {
  final fa = lang == 'fa';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      key: const Key('asr-consent'),
      icon: const Icon(Icons.mic_rounded),
      title: RubyLabel(tr(
        fa ? 'تشخیص گفتار آفلاین فارسی دانلود شود؟' : 'تشخیص گفتار آفلاین ژاپنی دانلود شود؟',
        fa ? 'ペルシア語《ご》の音声認識《おんせいにんしき》をダウンロードしますか？' : '日本語《にほんご》の音声認識《おんせいにんしき》をダウンロードしますか？',
      )),
      content: RubyLabel(tr(
        'لینوکس تشخیص گفتار سیستمی ندارد. برای اینکه میکروفون کار کند، مدل TinyASR (مجوز Apache-2.0) یک بار از سرور برنامه دانلود می‌شود: ${_mb(asrDownloadBytes(lang))}.\n'
            'بعد از آن همه‌چیز روی همین دستگاه انجام می‌شود و صدای شما به هیچ‌جا فرستاده نمی‌شود. هر وقت خواستید از «بسته‌های دانلودی» حذفش کنید.',
        'Linux にはシステムの音声認識《おんせいにんしき》がありません。マイクを使うために、TinyASR のモデル（Apache-2.0）をアプリのサーバーから一度《いちど》だけダウンロードします：${_mb(asrDownloadBytes(lang))}。\n'
            'そのあとは全部《ぜんぶ》このパソコンの中で動き、声はどこにも送りません。「ダウンロード」の画面《がめん》からいつでも削除《さくじょ》できます。',
      )),
      actions: [
        TextButton(key: const Key('asr-consent-no'), onPressed: () => Navigator.pop(c, false), child: Text(tr('حالا نه', '今はしない'))),
        FilledButton(key: const Key('asr-consent-yes'), onPressed: () => Navigator.pop(c, true), child: Text(tr('دانلود', 'ダウンロード'))),
      ],
    ),
  );
  return ok ?? false;
}

/// For TinyAsrSpeechInput.askDownload: asks, then shows the download's progress while PackManager fetches it.
Future<bool> askAsrDownloadFromRoot(String lang) async {
  final ctx = rootNavigatorKey.currentContext;
  if (ctx == null || !ctx.mounted) return false;
  if (!await confirmAsrDownload(ctx, lang)) return false;
  final pack = packById(asrPackId(lang));
  if (pack == null || !ctx.mounted) return true;
  final m = PackManager.instance;
  final nav = Navigator.of(ctx, rootNavigator: true);
  var open = true;
  // progress dialog, closed when the pack is installed or failed
  void listener() {
    if (open && m.state(pack) != PackState.downloading && m.loaded) {
      open = false;
      m.removeListener(listener);
      if (nav.canPop()) nav.pop();
    }
  }

  Future<void>.delayed(const Duration(milliseconds: 300), () => m.addListener(listener));
  unawaited(showDialog<void>(
    context: ctx,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      key: const Key('asr-downloading'),
      title: Text(tr('در حال دانلود تشخیص گفتار…', '音声認識をダウンロード中…')),
      content: ListenableBuilder(
        listenable: m,
        builder: (_, _) => Column(mainAxisSize: MainAxisSize.min, children: [
          LinearProgressIndicator(value: m.progress(pack) <= 0 ? null : m.progress(pack)),
          const SizedBox(height: 8),
          Text('${_mb((m.progress(pack) * pack.bytes).round())} / ${_mb(pack.bytes)}'),
        ]),
      ),
    ),
  ));
  return true;
}
