// Settings → «بسته‌های دانلودی»: optional content downloads only when the user asks. Per pack: size, state
// (دانلود نشده / در حال دانلود ٪ / نصب شده) and download/delete; «دانلود همه» fetches every pending pack at once
// with one combined progress bar. On mobile data it asks first, with the size.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/packs.dart';
import '../../core/connectivity/connectivity_service.dart' show guardedConnectivity;
import '../../core/widgets/cn_widgets.dart';

String faMb(int bytes) => '${faDigits((bytes / (1024 * 1024)).toStringAsFixed(1)).replaceAll('.', '٫')} مگابایت';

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
      title: const Text('دانلود با اینترنت همراه'),
      content: Text('حجم دانلود ${faMb(bytes)} است و از بسته‌ی اینترنت همراه شما کم می‌شود. ادامه می‌دهید؟'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('بعداً با Wi‑Fi')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('دانلود')),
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
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دانلود نشد: $e')));
  }

  Future<void> _install(DownloadPack p) async {
    if (!await confirmPackDownload(context, p.bytes, mobileCheck: widget.mobileCheck)) return;
    try {
      await _m.install(p);
    } catch (e) {
      _err(e);
    }
  }

  Future<void> _installAll() async {
    final bytes = _m.pending.fold(0, (a, p) => a + p.bytes);
    if (!await confirmPackDownload(context, bytes, mobileCheck: widget.mobileCheck)) return;
    final failed = await _m.installAll();
    if (failed.isNotEmpty) _err(failed.map((p) => p.titleFa).join('، '));
  }

  Future<void> _remove(DownloadPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('حذف «${p.titleFa}»؟'),
        content: Text('${faMb(p.bytes)} آزاد می‌شود. هر وقت خواستید دوباره دانلود کنید.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: CN.primary), onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) await _m.remove(p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('بسته‌های دانلودی')),
      body: ListenableBuilder(
        listenable: _m,
        builder: (context, _) {
          final pending = _m.pending;
          final combined = _m.combinedProgress;
          final pendingBytes = pending.fold(0, (a, p) => a + p.bytes);
          return ListView(
            padding: cnPagePadding(context, top: 8),
            children: [
              const GoldNote(text: 'این محتواها داخل برنامه نیستند و فقط وقتی خودتان بخواهید دانلود می‌شوند. هر بسته کامل دانلود و با SHA256 بررسی می‌شود.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('packs-download-all'),
                style: FilledButton.styleFrom(backgroundColor: CN.primary, foregroundColor: CN.text, minimumSize: const Size.fromHeight(48)),
                onPressed: !_m.loaded || pending.isEmpty || _m.anyDownloading ? null : _installAll,
                icon: const Icon(Icons.download_for_offline_rounded),
                label: Text(pending.isEmpty && _m.loaded ? 'همه‌ی بسته‌ها نصب شده‌اند' : 'دانلود همه (${faMb(pendingBytes)})'),
              ),
              if (combined != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(key: const Key('packs-combined-progress'), value: combined, color: CN.accent, backgroundColor: CN.surface),
                const SizedBox(height: 4),
                Text('در حال دانلود: ${faDigits((combined * 100).floor())}٪', style: TextStyle(color: CN.accent)),
              ],
              const SizedBox(height: 12),
              for (final p in _m.packs) _PackCard(pack: p, m: _m, onInstall: () => _install(p), onRemove: () => _remove(p)),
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
      PackState.notInstalled => (m.loaded ? 'دانلود نشده' : '…', CN.text.withValues(alpha: 0.6)),
      PackState.downloading => ('در حال دانلود $pct٪', CN.accent),
      PackState.installed => ('نصب شده', CN.audio),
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
            Expanded(child: Text(pack.titleFa, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: CN.text))),
            Text(faMb(pack.bytes), style: TextStyle(color: CN.accent, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          Text(pack.descFa, style: TextStyle(fontSize: 13, color: CN.text.withValues(alpha: 0.75))),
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
                label: const Text('دانلود'),
              ),
            if (st == PackState.installed)
              OutlinedButton.icon(
                key: Key('pack-delete-${pack.id}'),
                style: OutlinedButton.styleFrom(foregroundColor: CN.primary),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('حذف'),
              ),
          ]),
          if (m.errors[pack.id] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('خطا: ${m.errors[pack.id]}', style: TextStyle(color: CN.primaryText, fontSize: 12))),
        ]),
      ),
    );
  }
}
