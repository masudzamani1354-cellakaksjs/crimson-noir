import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Searchable list of stored translations (works fully offline).
class HistoryList extends StatefulWidget {
  const HistoryList({super.key, required this.favoritesOnly, required this.detailsBase, this.empty});
  final bool favoritesOnly;
  final String detailsBase; // e.g. /history/item
  final Widget? empty;
  @override
  State<HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<HistoryList> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<HistoryEntry>? _items;

  @override
  void initState() {
    super.initState();
    AppServices.I.db.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AppServices.I.db.revision.removeListener(_load);
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final items = await AppServices.I.db.history(query: _q.text, favoritesOnly: widget.favoritesOnly);
    if (mounted) setState(() => _items = items);
  }

  Future<bool> _confirmDelete() async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: RubyLabel(tr('حذف این ترجمه؟', 'この訳を削除《さくじょ》しますか？')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('انصراف', 'キャンセル'), style: TextStyle(color: CN.textDim)),
            ),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: RubyLabel(tr('حذف', '削除《さくじょ》'))),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _q,
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), _load);
              setState(() {});
            },
            decoration: InputDecoration(
              hintText: tr('جست‌وجو در متن و ترجمه…', '文と訳の中をさがす…'),
              prefixIcon: Icon(Icons.search_rounded, color: CN.textDim),
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _q.clear();
                        _load();
                        setState(() {});
                      },
                      icon: Icon(Icons.close_rounded, color: CN.textDim),
                    ),
            ),
          ),
        ),
        Expanded(
          child: items == null
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: const [SkeletonCard(lines: 2), SizedBox(height: 10), SkeletonCard(lines: 2)],
                )
              : items.isEmpty
              ? (_q.text.isNotEmpty
                    ? EmptyState(icon: Icons.search_off_rounded, title: tr('چیزی پیدا نشد', '見つかりませんでした'))
                    : widget.empty ?? EmptyState(icon: Icons.history_rounded, title: tr('هنوز ترجمه‌ای ندارید', 'まだ訳がありません')))
              : RefreshIndicator(
                  color: CN.primary,
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: cnPagePadding(context),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final e = items[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Dismissible(
                          key: ValueKey('h-${e.id}'),
                          direction: DismissDirection.endToStart,
                          confirmDismiss: (_) => _confirmDelete(),
                          onDismissed: (_) {
                            Haptics.medium();
                            AppServices.I.db.deleteHistory(e.id);
                          },
                          background: Container(
                            alignment: AlignmentDirectional.centerEnd,
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20)),
                            child: Icon(Icons.delete_outline_rounded, color: CN.primary),
                          ),
                          child: _HistoryCard(e: e, onTap: () => context.push('${widget.detailsBase}/${e.id}')),
                        ),
                      ).stagger(i.clamp(0, 10), stepMs: 45);
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.e, required this.onTap});
  final HistoryEntry e;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final faJa = e.direction == 'fa-ja' || (e.direction == 'auto' && e.japaneseText.isNotEmpty && e.japaneseText != e.sourceText);
    return Hero(
      tag: 'history-${e.id}',
      child: Material(
        type: MaterialType.transparency,
        child: PressableCard(
          onTap: onTap,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(e.mode == 'manga' ? Icons.auto_stories_rounded : Icons.translate_rounded, size: 16, color: CN.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      faJa ? tr('فارسی → ژاپنی', 'ペルシア語 → 日本語') : tr('ژاپنی → فارسی', '日本語 → ペルシア語'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: CN.textDim),
                    ),
                  ),
                  Flexible(
                    child: Text(faTime(e.createdAt), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
                  ),
                  const SizedBox(width: 4),
                  _FavButton(e: e),
                ],
              ),
              const SizedBox(height: 6),
              if (e.japaneseText.isNotEmpty) JaText(e.japaneseText.replaceAll('\n', ' '), size: 15, selectable: false, maxLines: 2),
              const SizedBox(height: 4),
              Text(
                (faJa ? e.sourceText : e.translation).replaceAll('\n', ' '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: CN.text.withValues(alpha: 0.85), fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavButton extends StatelessWidget {
  const _FavButton({required this.e});
  final HistoryEntry e;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: e.favorite ? tr('حذف از علاقه‌مندی‌ها', 'お気に入りから外す') : tr('افزودن به علاقه‌مندی‌ها', 'お気に入りに追加'),
    onPressed: () {
      Haptics.light();
      AppServices.I.db.setFavorite(e.id, !e.favorite);
    },
    icon: AnimatedSwitcher(
      duration: CN.medium,
      transitionBuilder: (c, a) => ScaleTransition(
        scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
        child: c,
      ),
      child: Icon(
        e.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        key: ValueKey(e.favorite),
        size: 20,
        color: e.favorite ? CN.primary : CN.textFaint,
      ),
    ),
  );
}
