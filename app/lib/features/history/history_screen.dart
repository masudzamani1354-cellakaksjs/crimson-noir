import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import 'history_list.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('پاک کردن تاریخچه؟'),
        content: const Text('همه‌ی ترجمه‌ها به‌جز علاقه‌مندی‌ها پاک می‌شوند.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('انصراف', style: TextStyle(color: CN.pearlDim)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('پاک کن')),
        ],
      ),
    );
    if (ok != true) return;
    Haptics.heavy();
    final n = await AppServices.I.db.clearHistory();
    if (context.mounted) showCnSnack(context, '${faDigits(n)} مورد پاک شد', icon: Icons.delete_sweep_outlined);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تاریخچه'),
        actions: [
          IconButton(
            tooltip: 'علاقه‌مندی‌ها',
            onPressed: () => context.push('/favorites'),
            icon: const Icon(Icons.favorite_border_rounded),
          ),
          IconButton(tooltip: 'پاک کردن تاریخچه', onPressed: () => _clear(context), icon: const Icon(Icons.delete_sweep_outlined)),
          const NetIndicator(compact: true),
        ],
      ),
      body: HistoryList(
        favoritesOnly: false,
        detailsBase: '/history/item',
        empty: EmptyState(
          icon: Icons.history_rounded,
          title: 'هنوز ترجمه‌ای ندارید',
          subtitle: 'ترجمه‌ها اینجا ذخیره می‌شوند و بدون اینترنت هم در دسترس‌اند.',
          action: FilledButton.icon(
            onPressed: () => context.go('/translator'),
            icon: const Icon(Icons.translate_rounded),
            label: const Text('اولین ترجمه'),
          ),
        ),
      ),
    );
  }
}
