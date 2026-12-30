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
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Saved words, personal collections and spaced review — all offline.
class VocabularyScreen extends StatelessWidget {
  const VocabularyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('واژگان من', 'わたしの単語')),
          bottom: TabBar(
            indicatorColor: CN.primary,
            labelColor: CN.text,
            labelStyle: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontWeight: FontWeight.w800),
            tabs: [
              Tab(text: tr('واژه‌های ذخیره‌شده', '保存した単語')),
              Tab(text: tr('مجموعه‌ها', '単語帳')),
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
      decoration: CN.card(glow: due > 0 ? CN.accent : null, border: due > 0 ? CN.accent.withValues(alpha: 0.4) : null),
      child: Row(
        children: [
          Icon(
            Icons.style_rounded,
            size: 36,
            color: due > 0 ? CN.accent : CN.textDim,
          ).animate(onPlay: (c) => due > 0 ? c.repeat(reverse: true) : null).rotate(begin: -0.03, end: 0.03, duration: 900.ms).isolated(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  due > 0 ? tr('${faDigits(due)} کارت برای مرور آماده است', '復習できるカードが ${due} 枚あります') : tr('فعلاً کارتی برای مرور نیست', '今は復習するカードはありません'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (collectionId == null)
                  Text(
                    tr('تسلط: ${faDigits(stats.mastered)} از ${faDigits(stats.total)} واژه', '覚えた単語：${stats.total} 語中 ${stats.mastered} 語'),
                    style: TextStyle(fontSize: 12, color: CN.textDim),
                  ),
              ],
            ),
          ),
          FilledButton(
            onPressed: total == 0
                ? null
                : () => Navigator.of(context).push(cnRoute(ReviewScreen(collectionId: collectionId, practiceAll: due == 0))),
            child: Text(due > 0 ? tr('مرور', '復習') : tr('تمرین آزاد', '自由に練習')),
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
      return EmptyState(
        icon: Icons.favorite_border_rounded,
        title: tr('هنوز واژه‌ای ذخیره نکرده‌اید', 'まだ単語を保存していません'),
        subtitle: tr('در واژه‌نامه روی ♥ بزنید تا واژه اینجا بیاید و در مرور روزانه شرکت کند.', '辞書で ♥ をタップすると、単語がここに入り、毎日の復習に出てきます。'),
      );
    }
    return ListView(
      padding: cnPagePadding(context, top: 12),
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
              decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20)),
              child: Icon(Icons.delete_outline_rounded, color: CN.primary),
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
                tooltip: tr('مجموعه‌ها', '単語帳'),
                icon: Icon(Icons.playlist_add_rounded, color: CN.textDim),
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
        backgroundColor: CN.surface,
        title: Text(tr('نام مجموعه', '単語帳の名前')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('مثلاً: واژه‌های انیمه', '例：アニメの言葉')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('انصراف', 'キャンセル'))),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: Text(tr('ذخیره', '保存'))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cols = user.collections();
    return ListView(
      padding: cnPagePadding(context, top: 12),
      children: [
        OutlinedButton.icon(
          onPressed: () async {
            final n = await _askName(context);
            if (n != null && n.isNotEmpty) user.createCollection(n);
          },
          icon: const Icon(Icons.add_rounded),
          label: Text(tr('مجموعهٔ تازه', '新しい単語帳')),
        ),
        const SizedBox(height: 12),
        if (cols.isEmpty)
          EmptyState(
            icon: Icons.collections_bookmark_outlined,
            title: tr('مجموعه‌ای ندارید', '単語帳はありません'),
            subtitle: tr('واژه‌ها را بر اساس موضوع دسته‌بندی کنید: مانگا، کار، سفر…', '単語をテーマごとに分けましょう：マンガ、仕事、旅行…'),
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
                    decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                    child: Text(
                      '集',
                      style: JaText.style(size: 22, weight: FontWeight.w700, color: CN.primary),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cols[i].name, style: const TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          tr('${faDigits(cols[i].count)} واژه · ${faDigits(user.dueCount(collectionId: cols[i].id))} برای مرور', '${cols[i].count} 語・復習 ${user.dueCount(collectionId: cols[i].id)}'),
                          style: TextStyle(fontSize: 12, color: CN.textDim),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: CN.surface,
                    onSelected: (v) async {
                      if (v == 'rename') {
                        final n = await _askName(context, initial: cols[i].name);
                        if (n != null && n.isNotEmpty) user.renameCollection(cols[i].id, n);
                      } else {
                        user.deleteCollection(cols[i].id);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'rename', child: Text(tr('تغییر نام', '名前を変える'))),
                      PopupMenuItem(value: 'delete', child: RubyLabel(tr('حذف مجموعه', '単語帳を削除《さくじょ》'))),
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
          appBar: AppBar(title: Text(c?.name ?? tr('مجموعه', '単語帳'))),
          body: c == null
              ? EmptyState(icon: Icons.delete_outline, title: tr('این مجموعه حذف شده است', 'この単語帳は削除《さくじょ》されました'))
              : _WordList(db: db, user: user, ids: user.collectionItems(collectionId), collectionId: collectionId),
        );
      },
    );
  }
}
