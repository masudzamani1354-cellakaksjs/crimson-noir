import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import 'history_list.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: RubyLabel(tr('پاک کردن تاریخچه؟', '履歴《りれき》を消しますか？')),
        content: Text(tr('همه‌ی ترجمه‌ها به‌جز علاقه‌مندی‌ها پاک می‌شوند.', 'お気に入り以外の訳が全部消えます。')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('انصراف', 'キャンセル'), style: TextStyle(color: CN.textDim)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('پاک کن', '消す'))),
        ],
      ),
    );
    if (ok != true) return;
    Haptics.heavy();
    final n = await AppServices.I.db.clearHistory();
    if (context.mounted) showCnSnack(context, tr('${faDigits(n)} مورد پاک شد', '${n} 件消しました'), icon: Icons.delete_sweep_outlined);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: RubyLabel(tr('تاریخچه', '履歴《りれき》')),
        actions: [
          IconButton(
            tooltip: tr('علاقه‌مندی‌ها', 'お気に入り'),
            onPressed: () => context.push('/favorites'),
            icon: const Icon(Icons.favorite_border_rounded),
          ),
          IconButton(tooltip: trp('پاک کردن تاریخچه', '履歴《りれき》を消す'), onPressed: () => _clear(context), icon: const Icon(Icons.delete_sweep_outlined)),
          const NetIndicator(compact: true),
        ],
      ),
      body: HistoryList(
        favoritesOnly: false,
        detailsBase: '/history/item',
        empty: EmptyState(
          icon: Icons.history_rounded,
          title: tr('هنوز ترجمه‌ای ندارید', 'まだ訳がありません'),
          subtitle: tr('ترجمه‌ها اینجا ذخیره می‌شوند و بدون اینترنت هم در دسترس‌اند.', '訳はここに保存され、インターネットなしでも見られます。'),
          action: FilledButton.icon(
            onPressed: () => context.go('/translator'),
            icon: const Icon(Icons.translate_rounded),
            label: RubyLabel(tr('اولین ترجمه', 'はじめての翻訳《ほんやく》')),
          ),
        ),
      ),
    );
  }
}
