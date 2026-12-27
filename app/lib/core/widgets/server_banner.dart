import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../connectivity/connectivity_service.dart';
import '../server_version.dart';
import '../services.dart';
import '../mode/app_side.dart';
import 'ruby_label.dart';

/// «سرور قدیمی است» banner (Reports, Settings): shown when the server's /v1/ping version is below
/// [kMinServerVersion] or it answered 404 for an endpoint this app calls. Hidden otherwise.
class ServerVersionBanner extends StatelessWidget {
  const ServerVersionBanner({super.key, this.connectivity});

  /// Defaults to the app's service (tests pass their own).
  final ConnectivityService? connectivity;

  @override
  Widget build(BuildContext context) {
    final c = connectivity ?? (AppServices.isReady ? AppServices.I.connectivity : null);
    if (c == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (!c.serverOutdated) return const SizedBox.shrink();
        final v = c.serverVersion;
        return Container(
          key: const Key('server-outdated-banner'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: CN.warning.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: CN.warning.withValues(alpha: 0.6)),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.system_update_alt_rounded, color: CN.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('سرور باید به‌روز شود', 'サーバーを新しくする必要があります'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 4),
                RubyLabel(
                  tr('نسخه‌ی سرور ${v == null ? 'نامعلوم (قدیمی)' : '\u200E$v\u200F'} است؛ این برنامه دست‌کم نسخه‌ی \u200E$kMinServerVersion\u200F را لازم دارد. '
                  'تا سرور (Cloudflare Worker) به‌روز نشود، «مکالمه»، «تمرین جمله‌ی خودم» و انتخاب خوانش کار نمی‌کنند. ترجمه‌ی معمولی کار می‌کند.', 'サーバーのバージョンは ${v == null ? '不明（古い）' : '$v'} です。このアプリにはバージョン $kMinServerVersion 以上が必要です。サーバー（Cloudflare Worker）を新しくするまで、「会話」「じぶんの文の練習」と読みの選択《せんたく》は動きません。ふつうの翻訳《ほんやく》は動きます。'),
                  style: TextStyle(fontSize: 12.5, height: 1.7, color: CN.textDim),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
