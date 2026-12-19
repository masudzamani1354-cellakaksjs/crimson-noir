import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/entry_detail_screen.dart';
import '../dictionary/user_store.dart';
import 'review_screen.dart';

/// Saved words, personal collections and spaced review — all offline.
class VocabularyScreen extends StatelessWidget {
  const VocabularyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('واژگان من'),
          bottom: const TabBar(
            indicatorColor: CN.crimson,
            labelColor: CN.pearl,
            labelStyle: TextStyle(fontFamily: CN.faFont, fontWeight: FontWeight.w800),
            tabs: [
              Tab(text: 'واژه‌های ذخیره‌شده'),
              Tab(text: 'مجموعه‌ها'),
            ],
          ),
        ),
        body: DictGate(
          builder: (context, db, user) => ListenableBuilder(
            listenable: user,
            builder: (context, _) => TabBarView(
              children: [
                _WordList(db: db, user: user, ids: user.favorites(), collectionId: null),
                _Collections(db: db, user: user),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewBanner extends StatelessWidget {
  const _ReviewBanner({required this.user, this.collectionId, required this.total});
  final UserStore user;
  final int? collectionId;
  final int total;

  @override
  Widget build(BuildContext context) {
    final due = user.dueCount(collectionId: collectionId);
    final stats = user.reviewStats();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(glow: due > 0 ? CN.gold : null, border: due > 0 ? CN.gold.withValues(alpha: 0.4) : null),
      child: Row(
        children: [
          Icon(
            Icons.style_rounded,
            size: 36,
            color: due > 0 ? CN.gold : CN.pearlDim,
          ).animate(onPlay: (c) => due > 0 ? c.repeat(reverse: true) : null).rotate(begin: -0.03, end: 0.03, duration: 900.ms),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  due > 0 ? '${faDigits(due)} کارت برای مرور آماده است' : 'فعلاً کارتی برای مرور نیست',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (collectionId == null)
                  Text(
                    'تسلط: ${faDigits(stats.mastered)} از ${faDigits(stats.total)} واژه',
                    style: TextStyle(fontSize: 12, color: CN.pearlDim),
                  ),
              ],
            ),
          ),
          FilledButton(
            onPressed: total == 0
                ? null
                : () => Navigator.of(context).push(cnRoute(ReviewScreen(collectionId: collectionId, practiceAll: due == 0))),
            child: Text(due > 0 ? 'مرور' : 'تمرین آزاد'),
          ),
        ],
      ),
    );
  }
}

class _WordList extends StatelessWidget {
  const _WordList({required this.db, required this.user, required this.ids, required this.collectionId});
  final DictDb db;
  final UserStore user;
  final List<int> ids;
  final int? collectionId;

  @override
  Widget build(BuildContext context) {
    final items = db.summaries(ids);
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.favorite_border_rounded,
        title: 'هنوز واژه‌ای ذخیره نکرده‌اید',
        subtitle: 'در واژه‌نامه روی ♥ بزنید تا واژه اینجا بیاید و در مرور روزانه شرکت کند.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        _ReviewBanner(user: user, collectionId: collectionId, total: items.length).stagger(0),
        const SizedBox(height: 14),
        for (var i = 0; i < items.length; i++)
          Dismissible(
            key: ValueKey('w-${items[i].id}-$collectionId'),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: AlignmentDirectional.centerEnd,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: CN.crimson.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20)),
              child: const Icon(Icons.delete_outline_rounded, color: CN.crimson),
            ),
            onDismissed: (_) {
              Haptics.light();
              if (collectionId == null) {
                user.setFavorite(items[i].id, false);
              } else {
                user.setInCollection(collectionId!, items[i].id, false);
              }
            },
            child: EntryTile(
              entry: items[i],
              index: i,
              persian: user.persianGloss(items[i].id),
              onTap: () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: items[i].id))),
              trailing: IconButton(
                tooltip: 'مجموعه‌ها',
                icon: Icon(Icons.playlist_add_rounded, color: CN.pearlDim),
                onPressed: () => showCollectionsSheet(context, user, items[i].id),
              ),
            ),
          ),
      ],
    );
  }
}

class _Collections extends StatelessWidget {
  const _Collections({required this.db, required this.user});
  final DictDb db;
  final UserStore user;

  Future<String?> _askName(BuildContext context, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: CN.graphite,
        title: const Text('نام مجموعه'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'مثلاً: واژه‌های انیمه'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('ذخیره')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cols = user.collections();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: [
        OutlinedButton.icon(
          onPressed: () async {
            final n = await _askName(context);
            if (n != null && n.isNotEmpty) user.createCollection(n);
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('مجموعهٔ تازه'),
        ),
        const SizedBox(height: 12),
        if (cols.isEmpty)
          const EmptyState(
            icon: Icons.collections_bookmark_outlined,
            title: 'مجموعه‌ای ندارید',
            subtitle: 'واژه‌ها را بر اساس موضوع دسته‌بندی کنید: مانگا، کار، سفر…',
          ),
        for (var i = 0; i < cols.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PressableCard(
              onTap: () => Navigator.of(context).push(cnRoute(_CollectionScreen(db: db, user: user, collectionId: cols[i].id))),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: CN.crimson.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                    child: Text(
                      '集',
                      style: JaText.style(size: 22, weight: FontWeight.w700, color: CN.crimson),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cols[i].name, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          '${faDigits(cols[i].count)} واژه · ${faDigits(user.dueCount(collectionId: cols[i].id))} برای مرور',
                          style: TextStyle(fontSize: 12, color: CN.pearlDim),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: CN.graphite,
                    onSelected: (v) async {
                      if (v == 'rename') {
                        final n = await _askName(context, initial: cols[i].name);
                        if (n != null && n.isNotEmpty) user.renameCollection(cols[i].id, n);
                      } else {
                        user.deleteCollection(cols[i].id);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                      PopupMenuItem(value: 'delete', child: Text('حذف مجموعه')),
                    ],
                  ),
                ],
              ),
            ).stagger(i),
          ),
      ],
    );
  }
}

class _CollectionScreen extends StatelessWidget {
  const _CollectionScreen({required this.db, required this.user, required this.collectionId});
  final DictDb db;
  final UserStore user;
  final int collectionId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: user,
      builder: (context, _) {
        final c = user.collections().where((x) => x.id == collectionId).firstOrNull;
        return Scaffold(
          appBar: AppBar(title: Text(c?.name ?? 'مجموعه')),
          body: c == null
              ? const EmptyState(icon: Icons.delete_outline, title: 'این مجموعه حذف شده است')
              : _WordList(db: db, user: user, ids: user.collectionItems(collectionId), collectionId: collectionId),
        );
      },
    );
  }
}
