import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import 'dict_db.dart';
import 'dict_widgets.dart';
import 'entry_detail_screen.dart';
import 'user_store.dart';

/// Offline dictionary: search by kanji, kana, romaji, English, or Persian (Persian goes through the
/// backend to get Japanese candidates, which are then looked up locally).
class DictionaryScreen extends StatelessWidget {
  const DictionaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('واژه‌نامه'),
        actions: [
          IconButton(tooltip: 'واژگان من', icon: const Icon(Icons.bookmarks_outlined), onPressed: () => context.push('/vocabulary')),
          const NetIndicator(compact: true),
        ],
      ),
      body: DictGate(
        builder: (context, db, user) => _DictionaryBody(db: db, user: user),
      ),
    );
  }
}

class _DictionaryBody extends StatefulWidget {
  const _DictionaryBody({required this.db, required this.user});
  final DictDb db;
  final UserStore user;
  @override
  State<_DictionaryBody> createState() => _DictionaryBodyState();
}

class _Section {
  _Section(this.title, this.items, {this.note});
  final String title;
  final String? note;
  final List<EntrySummary> items;
}

class _DictionaryBodyState extends State<_DictionaryBody> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<_Section> _sections = [];
  bool _busy = false;
  ApiException? _error;
  String? _aiJapanese;
  int _searchId = 0;

  @override
  void initState() {
    super.initState();
    widget.user.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.user.removeListener(_refresh);
    _debounce?.cancel();
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    if (DictDb.hasPersian(v)) {
      setState(() {}); // Persian waits for submit (it uses the AI backend)
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () => _search(v));
  }

  void _search(String raw) {
    final q = raw.trim();
    final id = ++_searchId;
    _error = null;
    _aiJapanese = null;
    if (q.isEmpty) {
      setState(() => _sections = []);
      return;
    }
    if (DictDb.hasPersian(q)) {
      _searchPersian(q, id);
      return;
    }
    final db = widget.db;
    final sections = <_Section>[];
    if (DictDb.hasJapanese(q)) {
      sections.add(_Section('ژاپنی', db.searchJapanese(q)));
    } else {
      final ro = db.searchRomaji(q);
      if (ro.isNotEmpty) sections.add(_Section('از روماجی', ro, note: romajiToHiragana(q)));
      final en = db.searchEnglish(q);
      final seen = {for (final e in ro) e.id};
      final enOnly = en.where((e) => !seen.contains(e.id)).toList();
      if (enOnly.isNotEmpty) sections.add(_Section('از معنی انگلیسی', enOnly));
    }
    setState(() => _sections = sections);
  }

  Future<void> _searchPersian(String q, int id) async {
    if (!AppServices.isReady) return;
    setState(() {
      _busy = true;
      _sections = [];
    });
    try {
      final res = await AppServices.I.api.translate(TranslateRequest(text: q, direction: TranslateDirection.faJa));
      final ja = res.japanese.trim();
      if (id != _searchId || !mounted) return;
      final words = <String>[ja];
      final r = await RomajiEngine.instance.convert(ja);
      for (final t in r.tokens) {
        if (t.reading == null && !t.uncertain) continue;
        if (t.pos == '助詞' || t.pos == '助動詞' || t.pos == '記号') continue;
        if (t.lemma != null) words.add(t.lemma!);
        words.add(t.surface);
      }
      final found = widget.db.searchCandidates(words.toSet().toList());
      setState(() {
        _aiJapanese = ja;
        _sections = [_Section('پیشنهادهای ژاپنی', found)];
      });
    } on ApiException catch (e) {
      if (mounted && id == _searchId) setState(() => _error = e);
    } finally {
      if (mounted && id == _searchId) setState(() => _busy = false);
    }
  }

  void _open(EntrySummary e) {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: e.id)));
  }

  @override
  Widget build(BuildContext context) {
    final text = _q.text.trim();
    final persian = DictDb.hasPersian(text);
    final latinOrJa = text.isNotEmpty && !persian;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              key: const Key('dict-search'),
              controller: _q,
              focusNode: _focus,
              textDirection: latinOrJa ? TextDirection.ltr : TextDirection.rtl,
              textInputAction: TextInputAction.search,
              style: JaText.style(size: 18),
              decoration: InputDecoration(
                hintText: 'کانجی، کانا، روماجی، انگلیسی یا فارسی…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _q.clear();
                          _search('');
                        },
                      ),
              ),
              onChanged: _onChanged,
              onSubmitted: _search,
            ),
          ),
        ),
        if (persian && !_busy && _sections.isEmpty && _error == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const GoldNote(
                    text: 'جست‌وجوی فارسی از سرور (هوش مصنوعی) معادل ژاپنی می‌گیرد و بعد آن‌ها را در واژه‌نامهٔ آفلاین پیدا می‌کند.',
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => _search(_q.text),
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: const Text('جست‌وجوی معادل ژاپنی'),
                  ),
                ],
              ),
            ).animate().fadeIn(duration: 260.ms),
          ),
        if (_busy)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(children: [SkeletonCard(lines: 2), SizedBox(height: 10), SkeletonCard(lines: 2)]),
            ),
          ),
        if (_error != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorPanel(error: _error!, onRetry: () => _search(_q.text)),
            ),
          ),
        if (_aiJapanese != null && _aiJapanese!.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: CN.card(border: CN.gold.withValues(alpha: 0.35)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('معادل پیشنهادی هوش مصنوعی', style: TextStyle(fontSize: 12, color: CN.gold.withValues(alpha: 0.9))),
                    const SizedBox(height: 6),
                    JaWithRomaji(_aiJapanese!, jaSize: 20, romajiSize: 14),
                  ],
                ),
              ),
            ),
          ),
        if (text.isEmpty)
          SliverToBoxAdapter(
            child: _Home(user: widget.user, db: widget.db, onOpen: _open),
          ),
        if (text.isNotEmpty && !_busy && _sections.every((s) => s.items.isEmpty) && !persian)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'چیزی پیدا نشد',
                subtitle: 'املای دیگری یا شکل ساده‌تر واژه را امتحان کنید.',
              ),
            ),
          ),
        for (final s in _sections)
          if (s.items.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                child: Row(
                  children: [
                    Text(
                      s.title,
                      style: const TextStyle(fontWeight: FontWeight.w800, color: CN.crimson),
                    ),
                    const SizedBox(width: 8),
                    Text(faDigits(s.items.length), style: TextStyle(color: CN.pearlDim, fontSize: 12)),
                    if (s.note != null) ...[const Spacer(), Text(s.note!, style: JaText.style(size: 13, color: CN.pearlDim))],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: s.items.length,
                itemBuilder: (context, i) {
                  final e = s.items[i];
                  return EntryTile(
                    entry: e,
                    index: i,
                    persian: widget.user.persianGloss(e.id),
                    onTap: () => _open(e),
                    trailing: FavoriteButton(
                      on: widget.user.isFavorite(e.id),
                      size: 22,
                      onChanged: (v) {
                        Haptics.light();
                        widget.user.setFavorite(e.id, v);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        const SliverToBoxAdapter(child: SizedBox(height: 120)), // floating nav bar
      ],
    );
  }
}

/// Start page: saved words, review shortcut, search tips.
class _Home extends StatelessWidget {
  const _Home({required this.user, required this.db, required this.onOpen});
  final UserStore user;
  final DictDb db;
  final ValueChanged<EntrySummary> onOpen;

  @override
  Widget build(BuildContext context) {
    final fav = db.summaries(user.favorites().take(8).toList());
    final due = user.dueCount();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: CN.card(glow: CN.crimson),
            child: Row(
              children: [
                Text(
                  '辞書',
                  style: JaText.style(size: 40, weight: FontWeight.w700, color: CN.crimson),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).shimmer(duration: 2400.ms, color: CN.pearl.withValues(alpha: 0.5)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${faDigits(db.meta('jmdict_entries') ?? '')} واژه، بدون اینترنت',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 4),
                      Text('JMdict و KANJIDIC2؛ معنی فارسی با هوش مصنوعی و برچسب‌دار.', style: TextStyle(fontSize: 12, color: CN.pearlDim)),
                    ],
                  ),
                ),
              ],
            ),
          ).stagger(0),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PressableCard(
                  onTap: () => context.push('/vocabulary'),
                  child: Row(
                    children: [
                      const Icon(Icons.favorite_rounded, color: CN.crimson),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'واژه‌های من: ${faDigits(user.favorites().length)}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PressableCard(
                  onTap: () => context.push('/vocabulary'),
                  glow: due > 0 ? CN.gold : null,
                  child: Row(
                    children: [
                      Icon(Icons.style_rounded, color: due > 0 ? CN.gold : CN.pearlDim),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('مرور امروز: ${faDigits(due)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ).stagger(1),
          const SizedBox(height: 14),
          const GoldNote(
            title: 'راهنمای جست‌وجو',
            text:
                'کانجی یا کانا (食べる، たべる)، روماجی (taberu یا tōkyō)، معنی انگلیسی (to eat) یا فارسی (خوردن). '
                'جست‌وجوی فارسی به اینترنت نیاز دارد؛ بقیه آفلاین است.',
          ).stagger(2),
          if (fav.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text('آخرین واژه‌های ذخیره‌شده', style: TextStyle(fontWeight: FontWeight.w800)).stagger(3),
            const SizedBox(height: 10),
            for (var i = 0; i < fav.length; i++)
              EntryTile(entry: fav[i], index: i, persian: user.persianGloss(fav[i].id), onTap: () => onOpen(fav[i])),
          ],
        ],
      ),
    );
  }
}
