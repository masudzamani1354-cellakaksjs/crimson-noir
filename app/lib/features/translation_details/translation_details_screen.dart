import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../audio/widgets/voice_picker.dart';
import '../../app/theme.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../manga/manga_screen.dart';
import '../translator/translator_controller.dart';
import 'result_view.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Full view of one stored translation (sections A–F). Works offline.
class TranslationDetailsScreen extends StatefulWidget {
  const TranslationDetailsScreen({super.key, required this.historyId});
  final int? historyId;
  @override
  State<TranslationDetailsScreen> createState() => _TranslationDetailsScreenState();
}

class _TranslationDetailsScreenState extends State<TranslationDetailsScreen> {
  late Future<HistoryEntry?> _f = _load();

  Future<HistoryEntry?> _load() async {
    final id = widget.historyId;
    if (id == null) return null;
    return AppServices.I.db.historyById(id);
  }

  Future<void> _delete(HistoryEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: RubyLabel(tr('حذف این ترجمه؟', 'この訳を削除《さくじょ》しますか？')),
        content: RubyLabel(tr('این مورد از تاریخچه (و علاقه‌مندی‌ها) پاک می‌شود.', '履歴《りれき》（とお気に入り）から消えます。')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('انصراف', 'キャンセル'), style: TextStyle(color: CN.textDim)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: RubyLabel(tr('حذف', '削除《さくじょ》'))),
        ],
      ),
    );
    if (ok != true) return;
    Haptics.medium();
    await AppServices.I.db.deleteHistory(e.id);
    if (mounted) {
      showCnSnack(context, trp('حذف شد', '削除《さくじょ》しました'), icon: Icons.delete_outline_rounded);
      context.pop();
    }
  }

  void _reuse(HistoryEntry e) {
    final c = e.mode == 'manga' ? TranslatorController.manga : TranslatorController.standard;
    c.setInput(e.sourceText);
    c.showStored(e.result, e.id);
    Haptics.light();
    if (e.mode == 'manga') {
      context.push('/manga');
    } else {
      context.go('/translator');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('جزئیات ترجمه', '訳のくわしい内容')),
        actions: [
          const VoiceMenuButton(),
          FutureBuilder<HistoryEntry?>(
            future: _f,
            builder: (context, s) => s.data == null
                ? const SizedBox.shrink()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(tooltip: trp('باز کردن در مترجم', '翻訳《ほんやく》画面で開く'), onPressed: () => _reuse(s.data!), icon: const Icon(Icons.edit_note_rounded)),
                      IconButton(tooltip: trp('حذف', '削除《さくじょ》'), onPressed: () => _delete(s.data!), icon: const Icon(Icons.delete_outline_rounded)),
                    ],
                  ),
          ),
          const NetIndicator(compact: true),
        ],
      ),
      body: FutureBuilder<HistoryEntry?>(
        future: _f,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return ListView(padding: const EdgeInsets.all(16), children: const [SkeletonCard(), SizedBox(height: 12), SkeletonCard()]);
          }
          final e = s.data;
          if (e == null) {
            return EmptyState(
              icon: Icons.search_off_rounded,
              title: tr('این ترجمه پیدا نشد', 'この訳が見つかりません'),
              subtitle: trp('ممکن است حذف شده باشد.', '削除《さくじょ》されたかもしれません。'),
              action: FilledButton(onPressed: () => setState(() => _f = _load()), child: Text(tr('دوباره بارگذاری', '読みこみ直す'))),
            );
          }
          final r = e.result;
          return ListView(
            padding: cnPagePadding(context),
            children: [
              Hero(
                tag: 'history-${e.id}',
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: CN.card(border: CN.primary.withValues(alpha: 0.3)),
                    child: Row(
                      children: [
                        Icon(e.mode == 'manga' ? Icons.auto_stories_rounded : Icons.translate_rounded, color: CN.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            e.sourceText.replaceAll('\n', ' '),
                            // a Japanese source reads left to right (its 。 and Latin stay in place)
                            textDirection: TranslatorController.looksPersian(e.sourceText) ? TextDirection.rtl : TextDirection.ltr,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(faTime(e.createdAt), style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
                      ],
                    ),
                  ),
                ),
              ),
              if (e.mode == 'manga') ...[MangaDialogueView(result: r), const SizedBox(height: 12)],
              TranslationResultView(result: r, historyId: e.id),
            ],
          );
        },
      ),
    );
  }
}
