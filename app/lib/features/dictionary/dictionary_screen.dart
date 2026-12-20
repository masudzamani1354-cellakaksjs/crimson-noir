import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/connectivity/connectivity_service.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import '../academy/character_detail_screen.dart';
import '../readings/reading_resolver.dart';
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
  List<KanjiInfo> _kanji = const [];
  bool _busy = false;

  /// Short Persian notice when an online extra (AI search) could not be reached; never blocks results.
  String? _netNote;
  String? _aiJapanese;
  int _searchId = 0;

  /// Online extras give up after this long (a filtered server must not leave a spinner forever).
  static const aiTimeout = Duration(seconds: 20);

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
    _debounce = Timer(const Duration(milliseconds: 220), () => _search(v));
  }

  /// Local search (always offline). [askAi]: a Persian query also asks the server for Japanese
  /// equivalents; the local results stay on screen whatever happens to that call.
  void _search(String raw, {bool askAi = false}) {
    final q = raw.trim();
    final id = ++_searchId;
    _netNote = null;
    _aiJapanese = null;
    _busy = false;
    if (q.isEmpty) {
      setState(() {
        _sections = [];
        _kanji = const [];
      });
      return;
    }
    final db = widget.db;
    final sections = <_Section>[];
    var kanji = const <KanjiInfo>[];
    try {
      if (DictDb.hasPersian(q)) {
        final fa = normalizePersian(q);
        final cached = db.summaries(widget.user.searchPersianCache(fa));
        if (cached.isNotEmpty) sections.add(_Section('از معنی‌های فارسی ذخیره‌شده', cached));
        final lemmas = ReadingResolver.instanceOrNull?.lemmasForGloss(fa) ?? const <String>[];
        final seen = {for (final e in cached) e.id};
        final viaReadings = db.searchCandidates(lemmas).where((e) => seen.add(e.id)).toList();
        if (viaReadings.isNotEmpty) sections.add(_Section('از معنی خوانش‌ها', viaReadings));
        kanji = db.searchKanji(fa, limit: 40);
        final single = db.searchCandidates([for (final k in kanji.take(12)) k.literal]).where((e) => seen.add(e.id)).toList();
        if (single.isNotEmpty) sections.add(_Section('واژه‌های تک‌کانجی با این معنی', single));
      } else if (DictDb.hasJapanese(q)) {
        sections.add(_Section('ژاپنی', db.searchJapanese(q)));
      } else {
        final ro = db.searchRomaji(q);
        if (ro.isNotEmpty) sections.add(_Section('از روماجی', ro, note: romajiToHiragana(q)));
        final en = db.searchEnglish(q);
        final seen = {for (final e in ro) e.id};
        final enOnly = en.where((e) => !seen.contains(e.id)).toList();
        if (enOnly.isNotEmpty) sections.add(_Section('از معنی انگلیسی', enOnly));
      }
    } catch (e) {
      debugPrint('dictionary search failed: $e');
    }
    setState(() {
      _sections = sections;
      _kanji = kanji;
    });
    if (askAi && DictDb.hasPersian(q)) unawaited(_searchPersianAi(q, id));
  }

  bool get _serverUsable {
    if (!AppServices.isReady) return false;
    final c = AppServices.I.connectivity;
    return c.deviceOnline && c.level != NetLevel.unreachable;
  }

  Future<void> _searchPersianAi(String q, int id) async {
    if (!_serverUsable) {
      setState(() => _netNote = AppServices.isReady && !AppServices.I.connectivity.deviceOnline
          ? 'آفلاین هستید؛ فقط نتایج واژه‌نامهٔ روی گوشی نشان داده شد.'
          : 'سرور در دسترس نیست (شاید فیلتر است)؛ فقط نتایج آفلاین نشان داده شد.');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await AppServices.I.api.translate(TranslateRequest(text: q, direction: TranslateDirection.faJa)).timeout(aiTimeout);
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
      if (id != _searchId || !mounted) return;
      setState(() {
        _aiJapanese = ja;
        _sections = [_Section('پیشنهادهای ژاپنی (هوش مصنوعی)', found), ..._sections];
      });
    } catch (e) {
      // Network extras fail quietly: the offline results stay, with one small notice.
      if (mounted && id == _searchId) {
        setState(() => _netNote = e is ApiException && e.kind == ApiErrorKind.offline
            ? 'آفلاین هستید؛ فقط نتایج واژه‌نامهٔ روی گوشی نشان داده شد.'
            : 'جست‌وجوی هوش مصنوعی انجام نشد (اتصال/سرور)؛ نتایج آفلاین نشان داده شد.');
      }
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
              onSubmitted: (v) => _search(v, askAi: DictDb.hasPersian(v)),
            ),
          ),
        ),
        if (persian && !_busy && _aiJapanese == null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('dict-ai-search'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: () => _search(_q.text, askAi: true),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('معادل ژاپنی با هوش مصنوعی (آنلاین)'),
                ),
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
        if (_netNote != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                key: const Key('dict-net-note'),
                children: [
                  Icon(Icons.cloud_off_rounded, size: 16, color: CN.pearlDim),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_netNote!, style: TextStyle(fontSize: 12, color: CN.pearlDim))),
                ],
              ),
            ).animate().fadeIn(duration: 250.ms),
          ),
        if (_kanji.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('کانجی با این معنی · ${faDigits(_kanji.length)}', style: const TextStyle(fontWeight: FontWeight.w800, color: CN.crimson)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _kanji.length; i++)
                        _KanjiChip(
                          info: _kanji[i],
                          onTap: () => Navigator.of(context).push(cnRoute(CharacterDetailScreen(character: _kanji[i].literal))),
                        ).animate(delay: (25 * (i % 20)).ms).fadeIn(duration: 220.ms).scaleXY(begin: 0.85, end: 1, curve: Curves.easeOutBack),
                    ],
                  ),
                ],
              ),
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
        if (text.isNotEmpty && !_busy && _sections.every((s) => s.items.isEmpty) && _kanji.isEmpty)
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
                    Flexible(
                      child: Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, color: CN.crimson),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(faDigits(s.items.length), style: TextStyle(color: CN.pearlDim, fontSize: 12)),
                    if (s.note != null) ...[
                      const SizedBox(width: 12),
                      const Spacer(),
                      Flexible(
                        child: Text(s.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: JaText.style(size: 13, color: CN.pearlDim)),
                      ),
                    ],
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
        SliverToBoxAdapter(child: SizedBox(height: cnBottomInset(context))), // system + floating nav bar
      ],
    );
  }
}

class _KanjiChip extends StatelessWidget {
  const _KanjiChip({required this.info, required this.onTap});
  final KanjiInfo info;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = info.mainMeaning ?? '';
    return PressableCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(info.literal, style: JaText.style(size: 24, weight: FontWeight.w700)),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.pearlDim)),
          ),
        ],
      ),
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
                'فارسی بدون اینترنت در معنی کانجی‌ها و معنی‌های ذخیره‌شده جست‌وجو می‌شود؛ معادل‌یابی با هوش مصنوعی آنلاین است.',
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
