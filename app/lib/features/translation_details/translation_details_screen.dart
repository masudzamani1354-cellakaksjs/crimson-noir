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
        title: const Text('حذف این ترجمه؟'),
        content: const Text('این مورد از تاریخچه (و علاقه‌مندی‌ها) پاک می‌شود.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('انصراف', style: TextStyle(color: CN.textDim)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    Haptics.medium();
    await AppServices.I.db.deleteHistory(e.id);
    if (mounted) {
      showCnSnack(context, 'حذف شد', icon: Icons.delete_outline_rounded);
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
        title: const Text('جزئیات ترجمه'),
        actions: [
          const VoiceMenuButton(),
          FutureBuilder<HistoryEntry?>(
            future: _f,
            builder: (context, s) => s.data == null
                ? const SizedBox.shrink()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(tooltip: 'باز کردن در مترجم', onPressed: () => _reuse(s.data!), icon: const Icon(Icons.edit_note_rounded)),
                      IconButton(tooltip: 'حذف', onPressed: () => _delete(s.data!), icon: const Icon(Icons.delete_outline_rounded)),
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
              title: 'این ترجمه پیدا نشد',
              subtitle: 'ممکن است حذف شده باشد.',
              action: FilledButton(onPressed: () => setState(() => _f = _load()), child: const Text('دوباره بارگذاری')),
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
