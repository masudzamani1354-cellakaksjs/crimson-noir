// Full-screen update card shown right after the opening animation when a newer build is out (app_update.dart).
// Android: no way past it (back is blocked, every route redirects here) until the new APK is installed; the download
// shows progress, resumes after a drop, is checked by SHA-256 and then opens Android's installer.
// Desktop: the Worker download link (open in browser / copy) and «بعداً» / 「あとで」.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../app/splash_screen.dart' show firstRunLocation;
import 'app_update.dart';

class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key, this.offer, this.downloader});
  final UpdateOffer? offer;
  final UpdateDownloader? downloader;
  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

enum _Phase { idle, downloading, verifying, installing, needPermission, failed }

class _UpdateScreenState extends State<UpdateScreen> with WidgetsBindingObserver {
  late final UpdateDownloader _dl = widget.downloader ?? UpdateDownloader.debugFactory?.call() ?? UpdateDownloader();
  _Phase _phase = _Phase.idle;
  DownloadProgress? _prog;
  String? _error;
  String? _apkPath;

  UpdateOffer? get _offer => widget.offer ?? AppUpdateGate.pending;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dl.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // back from "allow installs from this source" in Settings → try the installer again
    if (s == AppLifecycleState.resumed && _phase == _Phase.needPermission && _apkPath != null) unawaited(_install(_apkPath!));
  }

  Future<void> _start() async {
    final o = _offer;
    if (o == null || o.file.sha256 == null) return;
    setState(() {
      _phase = _Phase.downloading;
      _error = null;
    });
    try {
      final dir = await UpdateDownloader.defaultDir();
      final path = await _dl.download(
        url: o.url,
        name: o.file.name,
        sha256: o.file.sha256!,
        dir: dir,
        size: o.file.size,
        onProgress: (p) {
          if (!mounted) return;
          setState(() {
            _prog = p;
            if (o.file.size > 0 && p.received >= o.file.size) _phase = _Phase.verifying;
          });
        },
      );
      _apkPath = path;
      await _install(path);
    } on ChecksumMismatch {
      if (mounted) {
        setState(() {
          _phase = _Phase.failed;
          _error = tr('فایل دریافت‌شده سالم نبود (کد بررسی نخواند). دوباره دانلود کنید.', 'ダウンロードしたファイルが壊れていました（チェックサム不一致）。もう一度ダウンロードしてください。');
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _Phase.failed;
          _error = tr('دانلود قطع شد. با «ادامه‌ی دانلود» از همان‌جا ادامه می‌دهد.', 'ダウンロードが途切れました。「続きからダウンロード」で途中から再開します。');
        });
      }
    }
  }

  Future<void> _install(String path) async {
    if (!mounted) return;
    setState(() => _phase = _Phase.installing);
    final r = await AppUpdateGate.install(path);
    if (!mounted) return;
    setState(() {
      if (r == 'started') {
        _phase = _Phase.installing;
      } else if (r == 'need_permission') {
        _phase = _Phase.needPermission;
      } else {
        _phase = _Phase.failed;
        _error = tr('نصب‌کننده‌ی اندروید باز نشد ($r).', 'Android のインストーラーを開けませんでした（$r）。');
      }
    });
  }

  Future<void> _openLink(String url) async {
    try {
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else {
        await Process.run('xdg-open', [url]);
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _offer;
    final ja = isJaSide;
    final notes = o == null ? const <String>[] : (ja ? o.info.changelogJa : o.info.changelogFa);
    final size = o == null ? '' : sizeLabel(o.file.size, ja: ja);
    final blocking = o?.blocking ?? false;
    return PopScope(
      canPop: !blocking,
      child: Scaffold(
        key: const Key('update-screen'),
        backgroundColor: CN.bg,
        body: SafeArea(
          child: Directionality(
            textDirection: ja ? TextDirection.ltr : TextDirection.rtl,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
                  children: [
                    Icon(o == null ? Icons.verified_rounded : Icons.system_update_rounded, size: 64, color: o == null ? CN.audio : CN.primaryText),
                    const SizedBox(height: 14),
                    // opened with no offer (e.g. from a notification after the update was installed): say it is current
                    Text(o == null ? tr('Crimson Noir به‌روز است', 'Crimson Noir は最新です') : tr('نسخه‌ی تازه‌ی Crimson Noir آماده است', 'Crimson Noir の新しいバージョンがあります'),
                        key: Key(o == null ? 'update-none' : 'update-offer'),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: CN.text)),
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (o?.info.version case final v?) tr('نسخه‌ی $v', 'バージョン $v'),
                        if (o?.info.build case final b?) tr('ساخت $b', 'ビルド $b'),
                        if (size.isNotEmpty) tr('حجم $size', 'サイズ $size'),
                      ].join(' · '),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CN.textDim),
                    ),
                    const SizedBox(height: 18),
                    if (notes.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tr('تازه‌ها', '新しくなったこと'), style: TextStyle(fontWeight: FontWeight.w800, color: CN.accentText)),
                          const SizedBox(height: 6),
                          for (final n in notes)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Text('• $n', style: TextStyle(color: CN.text, height: 1.6)),
                            ),
                        ]),
                      ),
                    const SizedBox(height: 18),
                    if (blocking)
                      Text(tr('برای ادامه، برنامه را به‌روز کنید. داده‌ها و تنظیمات شما می‌مانند.', '続けるにはアプリを更新してください。データと設定はそのまま残ります。'),
                          textAlign: TextAlign.center, style: TextStyle(color: CN.textDim)),
                    const SizedBox(height: 14),
                    if (o != null && blocking) ..._androidActions(o) else if (o != null) ..._desktopActions(o),
                    if (o == null)
                      Center(
                        child: FilledButton(
                          key: const Key('update-back'),
                          onPressed: () => Navigator.of(context).canPop() ? Navigator.of(context).pop() : GoRouter.of(context).go('/'),
                          child: Text(tr('بازگشت', '戻る')),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _androidActions(UpdateOffer o) {
    final p = _prog;
    return [
      if (_phase == _Phase.downloading || _phase == _Phase.verifying) ...[
        LinearProgressIndicator(key: const Key('update-progress'), value: _phase == _Phase.verifying ? null : p?.fraction, minHeight: 8, borderRadius: BorderRadius.circular(8)),
        const SizedBox(height: 8),
        Text(
          _phase == _Phase.verifying
              ? tr('در حال بررسی سلامت فایل…', 'ファイルを確認しています…')
              : p == null
                  ? tr('در حال اتصال…', '接続しています…')
                  : '${sizeLabel(p.received, ja: isJaSide)} / ${sizeLabel(p.total, ja: isJaSide)}${p.fraction == null ? '' : '  (${(p.fraction! * 100).round()}%)'}',
          textAlign: TextAlign.center,
          style: TextStyle(color: CN.textDim),
        ),
      ],
      if (_phase == _Phase.needPermission)
        Text(
          tr('اندروید اجازه‌ی نصب از Crimson Noir را می‌خواهد: در صفحه‌ای که باز شد «اجازه از این منبع» را روشن کنید و برگردید.',
              'Android が Crimson Noir からのインストールの許可を求めています。開いた画面で「この提供元を許可」をオンにして戻ってください。'),
          textAlign: TextAlign.center,
          style: TextStyle(color: CN.text),
        ),
      if (_phase == _Phase.installing)
        Text(tr('نصب‌کننده باز شد؛ «نصب» یا «به‌روزرسانی» را بزنید.', 'インストーラーが開きました。「インストール」または「更新」を押してください。'), textAlign: TextAlign.center, style: TextStyle(color: CN.text)),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: CN.primaryText))),
      const SizedBox(height: 12),
      if (_phase == _Phase.idle || _phase == _Phase.failed)
        FilledButton.icon(
          key: const Key('update-download'),
          onPressed: _start,
          icon: const Icon(Icons.download_rounded),
          label: Text(_phase == _Phase.failed ? tr('ادامه‌ی دانلود', '続きからダウンロード') : tr('دانلود و نصب', 'ダウンロードしてインストール')),
        ),
      if ((_phase == _Phase.installing || _phase == _Phase.needPermission) && _apkPath != null)
        OutlinedButton(onPressed: () => _install(_apkPath!), child: Text(tr('باز کردن دوباره‌ی نصب‌کننده', 'インストーラーをもう一度開く'))),
    ];
  }

  List<Widget> _desktopActions(UpdateOffer o) => [
        FilledButton.icon(
          key: const Key('update-open-link'),
          onPressed: () => _openLink(o.url),
          icon: const Icon(Icons.download_rounded),
          label: Text(tr('دانلود ${o.file.name}', '${o.file.name} をダウンロード')),
        ),
        const SizedBox(height: 8),
        SelectableText(o.url, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(color: CN.textDim, fontSize: 12)),
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: o.url)),
          child: Text(tr('کپی نشانی', 'アドレスをコピー')),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('update-later'),
          onPressed: () {
            AppUpdateGate.deferred = true;
            context.go(firstRunLocation());
          },
          child: Text(tr('بعداً', 'あとで')),
        ),
      ];
}
