import 'package:flutter/material.dart';

import '../../core/widgets/cn_widgets.dart';
import '../history/history_list.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('علاقه‌مندی‌ها'), actions: const [NetIndicator(compact: true)]),
      body: const HistoryList(
        favoritesOnly: true,
        detailsBase: '/favorites/item',
        empty: EmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'علاقه‌مندی ندارید',
          subtitle: 'روی ♥ کنار هر ترجمه بزنید تا اینجا نگه داشته شود.',
        ),
      ),
    );
  }
}
