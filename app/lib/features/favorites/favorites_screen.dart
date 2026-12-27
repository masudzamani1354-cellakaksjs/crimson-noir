import 'package:flutter/material.dart';

import '../../core/widgets/cn_widgets.dart';
import '../history/history_list.dart';
import '../../core/mode/app_side.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('علاقه‌مندی‌ها', 'お気に入り')), actions: const [NetIndicator(compact: true)]),
      body: HistoryList(
        favoritesOnly: true,
        detailsBase: '/favorites/item',
        empty: EmptyState(
          icon: Icons.favorite_border_rounded,
          title: tr('علاقه‌مندی ندارید', 'お気に入りはありません'),
          subtitle: tr('روی ♥ کنار هر ترجمه بزنید تا اینجا نگه داشته شود.', '訳のとなりの ♥ をタップすると、ここに残せます。'),
        ),
      ),
    );
  }
}
