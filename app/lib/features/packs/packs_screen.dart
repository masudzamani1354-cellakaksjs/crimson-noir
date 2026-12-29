// Settings → «بسته‌های دانلودی»: optional content downloads only when the user asks. Per pack: size, state
// (دانلود نشده / در حال دانلود ٪ / نصب شده) and download/delete; «دانلود همه» fetches every pending pack at once
// with one combined progress bar. On mobile data it asks first, with the size.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/packs.dart';
import '../../audio/widgets/asr_consent.dart';
import '../../audio/voice_service.dart';
import '../../core/connectivity/connectivity_service.dart' show guardedConnectivity;
import '../../core/widgets/cn_widgets.dart';
import '../../core/mode/app_side.dart';
import '../../core/platform/desktop.dart';
import '../../core/widgets/ruby_label.dart';

String faMb(int bytes) => tr('${faDigits((bytes / (1024 * 1024)).toStringAsFixed(1)).replaceAll('.', '٫')} مگابایت', '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB');

/// True when the phone is on mobile data (not Wi-Fi/ethernet). Unknown → false.
Future<bool> onMobileData() async {
  try {
    final r = await guardedConnectivity(() => Connectivity().checkConnectivity());
    if (r == null) return false;
    return r.contains(ConnectivityResult.mobile) && !r.contains(ConnectivityResult.wifi) && !r.contains(ConnectivityResult.ethernet);
  } catch (_) {
    return false;
  }
}

/// Asks before a download on mobile data; true = go ahead.
Future<bool> confirmPackDownload(BuildContext context, int bytes, {Future<bool> Function()? mobileCheck}) async {
  if (!await (mobileCheck ?? onMobileData)()) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('دانلود با اینترنت همراه', 'モバイルデータでダウンロード')),
      content: Text(tr('حجم دانلود ${faMb(bytes)} است و از بسته‌ی اینترنت همراه شما کم می‌شود. ادامه می‌دهید؟', 'ダウンロードは ${jaMb(bytes)} で、モバイルデータを使います。続けますか？')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('بعداً با Wi‑Fi', 'あとで Wi‑Fi で'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('دانلود', 'ダウンロード'))),
      ],
    ),
  );
  return ok ?? false;
}

class PacksScreen extends StatefulWidget {
  const PacksScreen({super.key, this.mobileCheck});

  /// Test hook for the mobile-data check.
  final Future<bool> Function()? mobileCheck;
  @override
  State<PacksScreen> createState() => _PacksScreenState();
}

class _PacksScreenState extends State<PacksScreen> {
  PackManager get _m => PackManager.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_m.refresh());
  }

  void _err(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('دانلود نشد: $e', 'ダウンロードできませんでした：$e'))));
  }

  Future<void> _install(DownloadPack p) async {
    if (p.files.any((f) => f.kind == PackFileKind.asrModel) && !await confirmAsrDownload(context, p.id.endsWith('-ja') ? 'ja' : 'fa')) return;
    if (!mounted) return;
    if (!await confirmPackDownload(context, p.bytes, mobileCheck: widget.mobileCheck)) return;
    try {
      await _m.install(p);
    } catch (e) {
      _err(e);
      return;
    }
    if (mounted && _m.isInstalled(p.id)) _installedNote(p);
  }

  /// After a download: the pack works right away; for a voice, one tap makes it the voice in use.
  void _installedNote(DownloadPack p) {
    final canUse = _m.canUseNow(p);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      key: const Key('pack-installed-note'),
      duration: const Duration(seconds: 8),
      content: Text(canUse
          ? tr('«${p.titleFa}» نصب شد و همین الان قابل استفاده است.', '「${p.titleFa}」を入れました。すぐ使えます。')
          : tr('«${p.titleFa}» نصب شد و همین الان کار می‌کند (بدون بستن برنامه).', '「${p.titleFa}」を入れました。アプリを閉じなくても、もう使えます。')),
      action: canUse
          ? SnackBarAction(
              key: const Key('pack-use-now'),
              label: tr('استفاده کن', '使う'),
              onPressed: () => unawaited(_m.useNow(p, setOnDevice: (on) async {
                final vs = VoiceService.maybe;
                if (vs != null) await vs.prefs.setOnDevice(on);
              })),
            )
          : null,
    ));
  }

  Future<void> _installAll() async {
    // the offline speech recognizer (Linux) downloads only after its own consent
    final except = <String>{};
    for (final p in _m.pending) {
      if (!p.files.any((f) => f.kind == PackFileKind.asrModel)) continue;
      if (!mounted || !await confirmAsrDownload(context, p.id.endsWith('-ja') ? 'ja' : 'fa')) except.add(p.id);
    }
    if (!mounted) return;
    final bytes = _m.pending.where((p) => !except.contains(p.id)).fold(0, (a, p) => a + p.bytes);
    if (!await confirmPackDownload(context, bytes, mobileCheck: widget.mobileCheck)) return;
    final failed = await _m.installAll(except: except);
    if (failed.isNotEmpty) _err(failed.map((p) => p.titleFa).join(tr('، ', '、')));
  }

  Future<void> _remove(DownloadPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: RubyLabel(tr('حذف «${p.titleLabel}»؟', '「${p.titleLabel}」を削除《さくじょ》しますか？')),
        content: Text(tr('${faMb(p.bytes)} آزاد می‌شود. هر وقت خواستید دوباره دانلود کنید.', '${jaMb(p.bytes)} 空きます。いつでもまたダウンロードできます。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('انصراف', 'キャンセル'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: CN.primary), onPressed: () => Navigator.pop(c, true), child: RubyLabel(tr('حذف', '削除《さくじょ》'))),
        ],
      ),
    );
    if (ok == true) await _m.remove(p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('بسته‌های دانلودی', 'ダウンロード'))),
      body: ListenableBuilder(
        listenable: _m,
        builder: (context, _) {
          final pending = _m.pending;
          final combined = _m.combinedProgress;
          final pendingBytes = pending.fold(0, (a, p) => a + p.bytes);
          return ListView(
            padding: cnPagePadding(context, top: 8),
            children: [
              GoldNote(text: tr('این محتواها داخل برنامه نیستند و فقط وقتی خودتان بخواهید دانلود می‌شوند. هر بسته کامل دانلود و با SHA256 بررسی می‌شود.', 'ここにあるものはアプリに入っていません。自分でえらんだときだけダウンロードします。パックは全部ダウンロードしてから SHA256 で確かめます。')),
              if (hostOs == 'windows') ...[
                const SizedBox(height: 8),
                GoldNote(
                  key: const Key('packs-windows-speech'),
                  text: tr('تشخیص گفتار (میکروفون) در ویندوز با «Speech» خود ویندوز کار می‌کند و اینجا دانلودی ندارد. اگر میکروفون برای فارسی یا ژاپنی کار نکرد: '
                      'Settings ← Time & language ← Language & region ← زبان را اضافه کنید و در Language options همان زبان «Speech» را نصب کنید.',
                      'Windows のマイク（音声認識）は Windows の「Speech」で動くので、ここでダウンロードするものはありません。ペルシア語や日本語でマイクが使えないときは、'
                      'Settings → Time & language → Language & region で言語を追加し、その言語の Language options で「Speech」を入れてください。'),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('packs-download-all'),
                style: FilledButton.styleFrom(backgroundColor: CN.primary, foregroundColor: CN.text, minimumSize: const Size.fromHeight(48)),
                onPressed: !_m.loaded || pending.isEmpty || _m.anyDownloading ? null : _installAll,
                icon: const Icon(Icons.download_for_offline_rounded),
                label: Text(pending.isEmpty && _m.loaded ? tr('همه‌ی بسته‌ها نصب شده‌اند', 'パックは全部入っています') : tr('دانلود همه (${faMb(pendingBytes)})', '全部ダウンロード（${jaMb(pendingBytes)}）')),
              ),
              if (combined != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(key: const Key('packs-combined-progress'), value: combined, color: CN.accent, backgroundColor: CN.surface),
                const SizedBox(height: 4),
                Text(tr('در حال دانلود: ${faDigits((combined * 100).floor())}٪', 'ダウンロード中：${(combined * 100).floor()}%'), style: TextStyle(color: CN.accent)),
              ],
              const SizedBox(height: 12),
              for (final p in packsInSideOrder(_m.packs, AppSide.of(context) == AppSide.ja)) _PackCard(pack: p, m: _m, onInstall: () => _install(p), onRemove: () => _remove(p)),
            ],
          );
        },
      ),
    );
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({required this.pack, required this.m, required this.onInstall, required this.onRemove});
  final DownloadPack pack;
  final PackManager m;
  final VoidCallback onInstall, onRemove;

  @override
  Widget build(BuildContext context) {
    final st = m.state(pack);
    final pct = faDigits((m.progress(pack) * 100).floor());
    final (label, color) = switch (st) {
      PackState.notInstalled => (m.loaded ? tr('دانلود نشده', '未ダウンロード') : '…', CN.text.withValues(alpha: 0.6)),
      PackState.downloading => (tr('در حال دانلود $pct٪', 'ダウンロード中 $pct%'), CN.accent),
      PackState.installed => (tr('نصب شده', '入っています'), CN.audio),
    };
    return Card(
      key: Key('pack-${pack.id}'),
      color: CN.surface,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(pack.icon ?? Icons.record_voice_over_rounded, color: CN.audio),
            const SizedBox(width: 8),
            Expanded(child: RubyLabel(pack.titleLabel, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: CN.text))),
            Text(faMb(pack.bytes), style: TextStyle(color: CN.accent, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          RubyLabel(pack.descLabel, style: TextStyle(fontSize: 13, color: CN.text.withValues(alpha: 0.75))),
          const SizedBox(height: 10),
          if (st == PackState.downloading) ...[
            LinearProgressIndicator(value: m.progress(pack), color: CN.audio, backgroundColor: CN.bg),
            const SizedBox(height: 6),
          ],
          Row(children: [
            Expanded(child: Text(label, key: Key('pack-state-${pack.id}'), style: TextStyle(color: color, fontWeight: FontWeight.w500))),
            if (st == PackState.notInstalled && m.loaded)
              FilledButton.icon(
                key: Key('pack-download-${pack.id}'),
                style: FilledButton.styleFrom(backgroundColor: CN.audio, foregroundColor: CN.onAudio),
                onPressed: onInstall,
                icon: const Icon(Icons.download_rounded),
                label: Text(tr('دانلود', 'ダウンロード')),
              ),
            if (st == PackState.installed)
              OutlinedButton.icon(
                key: Key('pack-delete-${pack.id}'),
                style: OutlinedButton.styleFrom(foregroundColor: CN.primary),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
                label: RubyLabel(tr('حذف', '削除《さくじょ》')),
              ),
          ]),
          if (m.errors[pack.id] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('خطا: ${m.errors[pack.id]}', 'エラー：${m.errors[pack.id]}'), style: TextStyle(color: CN.primaryText, fontSize: 12))),
        ]),
      ),
    );
  }
}
