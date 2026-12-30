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
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Offline dictionary: search by kanji, kana, romaji, English, or Persian (Persian goes through the
/// backend to get Japanese candidates, which are then looked up locally).
class DictionaryScreen extends StatelessWidget {
  const DictionaryScreen({super.key, this.initialQuery});

  /// Opens with this search already typed (e.g. «مکالمه» offline: look up the words of an untranslated line).
  final String? initialQuery;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('واژه‌نامه', '辞書')),
        actions: [
          IconButton(tooltip: tr('واژگان من', 'わたしの単語'), icon: const Icon(Icons.bookmarks_outlined), onPressed: () => context.push('/vocabulary')),
          const NetIndicator(compact: true),
        ],
      ),
      body: DictGate(
        builder: (context, db, user) => _DictionaryBody(db: db, user: user, initialQuery: initialQuery),
      ),
    );
  }
}

class _DictionaryBody extends StatefulWidget {
  const _DictionaryBody({required this.db, required this.user, this.initialQuery});
  final DictDb db;
  final UserStore user;
  final String? initialQuery;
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
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty) {
      _q.text = q;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(q);
      });
    }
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
    // the user's own stores are small and answered here; the dictionary scan runs in the background
    var cachedIds = const <int>[];
    var lemmas = const <String>[];
    if (DictDb.hasPersian(q)) {
      final fa = normalizePersian(q);
      try {
        cachedIds = widget.user.searchPersianCache(fa);
        lemmas = ReadingResolver.instanceOrNull?.lemmasForGloss(fa) ?? const <String>[];
      } catch (e) {
        debugPrint('dictionary search (own stores) failed: $e');
      }
    }
    final Future<DictSearchResult> run = db.isReady
        ? dictSearchInBackground(db, q, cachedFaIds: cachedIds, readingLemmas: lemmas)
        : Future.value((sections: const <DictSearchSection>[], kanji: const <KanjiInfo>[]));
    run.then((r) {
      if (id != _searchId || !mounted) return; // a newer keystroke won: drop this stale result
      setState(() {
        _sections = [for (final s in r.sections) _Section(s.title, s.items, note: s.note)];
        _kanji = r.kanji;
      });
    }, onError: (Object e) {
      debugPrint('dictionary search failed: $e');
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
          ? tr('آفلاین هستید؛ فقط نتایج واژه‌نامهٔ روی گوشی نشان داده شد.', 'オフラインです。端末《たんまつ》の辞書の結果だけを出しました。')
          : tr('سرور در دسترس نیست (شاید فیلتر است)؛ فقط نتایج آفلاین نشان داده شد.', 'サーバーにつながりません（ブロックされているかもしれません）。オフラインの結果だけを出しました。'));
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
        _sections = [_Section(tr('پیشنهادهای ژاپنی (هوش مصنوعی)', '日本語の候補（AI）'), found), ..._sections];
      });
    } catch (e) {
      // Network extras fail quietly: the offline results stay, with one small notice.
      if (mounted && id == _searchId) {
        setState(() => _netNote = e is ApiException && e.kind == ApiErrorKind.offline
            ? tr('آفلاین هستید؛ فقط نتایج واژه‌نامهٔ روی گوشی نشان داده شد.', 'オフラインです。端末《たんまつ》の辞書の結果だけを出しました。')
            : tr('جست‌وجوی هوش مصنوعی انجام نشد (اتصال/سرور)؛ نتایج آفلاین نشان داده شد.', 'AI検索《けんさく》ができませんでした（接続かサーバー）。オフラインの結果を出しました。'));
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
                hintText: tr('کانجی، کانا، روماجی، انگلیسی یا فارسی…', '漢字・かな・ローマ字・英語・ペルシア語…'),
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
                  label: Text(tr('معادل ژاپنی با هوش مصنوعی (آنلاین)', 'AIで日本語の言い方をさがす（オンライン）')),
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
                  Icon(Icons.cloud_off_rounded, size: 16, color: CN.textDim),
                  const SizedBox(width: 6),
                  Expanded(child: RubyLabel(_netNote!, style: TextStyle(fontSize: 12, color: CN.textDim))),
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
                  Text(tr('کانجی با این معنی · ${faDigits(_kanji.length)}', 'この意味の漢字・${_kanji.length}'), style: TextStyle(fontWeight: FontWeight.w800, color: CN.primaryText)),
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
                decoration: CN.card(border: CN.accent.withValues(alpha: 0.35)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('معادل پیشنهادی هوش مصنوعی', 'AIが出した言い方'), style: TextStyle(fontSize: 12, color: CN.accent.withValues(alpha: 0.9))),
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
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: tr('چیزی پیدا نشد', '見つかりませんでした'),
                subtitle: tr('املای دیگری یا شکل ساده‌تر واژه را امتحان کنید.', '別の書き方か、もっと簡単な形でさがしてみてください。'),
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
                        style: TextStyle(fontWeight: FontWeight.w800, color: CN.primaryText),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(faDigits(s.items.length), style: TextStyle(color: CN.textDim, fontSize: 12)),
                    if (s.note != null) ...[
                      const SizedBox(width: 12),
                      const Spacer(),
                      Flexible(
                        child: Text(s.note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: JaText.style(size: 13, color: CN.textDim)),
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
            child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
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
            decoration: CN.card(glow: CN.primary),
            child: Row(
              children: [
                Text(
                  '辞書',
                  style: JaText.style(size: 40, weight: FontWeight.w700, color: CN.primary),
                ).animate(onPlay: (c) => loopFew(c, reverse: true)).shimmer(duration: 2400.ms, color: CN.text.withValues(alpha: 0.5)).isolated(),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('${faDigits(db.meta('jmdict_entries') ?? '')} واژه، بدون اینترنت', '${db.meta('jmdict_entries') ?? ''} 語・インターネットなしで使えます'),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 4),
                      Text(tr('JMdict و KANJIDIC2؛ معنی فارسی با هوش مصنوعی و برچسب‌دار.', 'JMdict と KANJIDIC2。ペルシア語の意味はAIの訳で、印がついています。'), style: TextStyle(fontSize: 12, color: CN.textDim)),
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
                      Icon(Icons.favorite_rounded, color: CN.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr('واژه‌های من: ${faDigits(user.favorites().length)}', 'わたしの単語：${user.favorites().length}'),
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
                  glow: due > 0 ? CN.accent : null,
                  child: Row(
                    children: [
                      Icon(Icons.style_rounded, color: due > 0 ? CN.accent : CN.textDim),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('مرور امروز: ${faDigits(due)}', '今日の復習：$due'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ).stagger(1),
          const SizedBox(height: 14),
          GoldNote(
            title: tr('راهنمای جست‌وجو', 'さがし方'),
            text:
                tr('کانجی یا کانا (食べる، たべる)، روماجی (taberu یا tōkyō)، معنی انگلیسی (to eat) یا فارسی (خوردن). '
                'فارسی بدون اینترنت در معنی کانجی‌ها و معنی‌های ذخیره‌شده جست‌وجو می‌شود؛ معادل‌یابی با هوش مصنوعی آنلاین است.', '漢字・かな（食べる、たべる）、ローマ字（taberu、tōkyō）、英語の意味（to eat）、ペルシア語（خوردن）でさがせます。ペルシア語は、インターネットなしでも漢字の意味と保存した意味からさがします。言い方さがしはAI（オンライン）です。'),
          ).stagger(2),
          if (fav.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(tr('آخرین واژه‌های ذخیره‌شده', '最近保存した単語'), style: TextStyle(fontWeight: FontWeight.w800)).stagger(3),
            const SizedBox(height: 10),
            for (var i = 0; i < fav.length; i++)
              EntryTile(entry: fav[i], index: i, persian: user.persianGloss(fav[i].id), onTap: () => onOpen(fav[i])),
          ],
        ],
      ),
    );
  }
}
