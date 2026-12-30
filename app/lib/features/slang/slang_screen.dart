// «اصطلاحات»: Japanese slang for Persian speakers and Persian slang for Japanese learners (both packs, see
// slang_model.dart). Categories, search (Persian normalisation + kana/romaji/Finglish), favourites, audio on tap,
// quiz, and a lazy list (ListView.builder; packs parsed off the UI thread). Every colour comes from the theme
// tokens (CN), so the screen reads correctly in every theme, light and dark (test/slang_screen_test.dart).
//
// Voices (product rule, voice_policy.dart): youth / school entries use the cheerful real VOICEVOX style
// (九州そら あまあま, slot f_young + happy) and never a seductive style; adult (sexual) entries use the neutral voice
// of an official adult speaker (青山龍星, slot m_adult + neutral); insults use that adult speaker (its real angry
// style where the entry is angry). Persian goes through the Persian voice (Edge Dilara/Farid or Piper on device).
// One engine per utterance; the speaking engine is shown under the button (SpeakButton).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../audio/widgets/fa_karaoke.dart';
import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/desktop_layout.dart';
import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/fa_speak.dart';
import '../../audio/widgets/speak.dart';
import '../study/dna_sheet.dart' show DnaButton;
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/off_main.dart';
import '../course/course_store.dart' show CourseAge, AgeGroupX;
import '../course/course_widgets.dart' show showAgeGate;
import 'slang_model.dart';
import 'slang_store.dart';
import 'idiom_ai.dart';
import '../../core/widgets/ruby_label.dart';
import '../../core/widgets/bidi_text.dart';

/// The voice an entry is spoken with (see the file comment).
VoiceSelection slangVoice(SlangEntry e) {
  if (e.isAdult || e.voice == 'adult_neutral') return const VoiceSelection(slot: 'm_adult', emotion: 'neutral');
  if (e.cat == 'insult') return VoiceSelection(slot: 'm_adult', emotion: e.register.contains('angry') ? 'angry' : 'neutral');
  if (e.voice == 'cheerful' || e.cat == 'youth' || e.cat == 'school') return const VoiceSelection(slot: 'f_young', emotion: 'happy');
  return const VoiceSelection(slot: 'f_young', emotion: 'neutral');
}

/// Request for the Japanese side of an entry: the headword (its verified kana reading) or a Japanese sentence.
SpeakRequest slangJa(SlangEntry e, String text, String part) =>
    SpeakRequest(text, voice: slangVoice(e), character: true, key: 'slang:${e.id}:$part');

SpeakRequest slangFa(SlangEntry e, String text, String part) => SpeakRequest(text, lang: 'fa', key: 'slang:${e.id}:$part');

class SlangScreen extends StatefulWidget {
  /// The pack follows the side («کشوهای جدا»): Persian speakers get the Japanese pack (slang-ja), Japanese speakers
  /// the Persian pack (slang-fa). There is no switch on this screen; Settings «زبان من» changes the side.
  const SlangScreen({super.key, this.store, this.initialPack, this.section = 'slang', this.initialCat});
  final SlangStore? store;
  final String? initialPack;

  /// Category chip selected when the screen opens (the «ادبی» screen opens ことわざ / 四字熟語 directly).
  final String? initialCat;

  /// 'slang' («اصطلاحات»), 'kinaye' («کنایه») or 'proverb' («ضرب‌المثل»): same screen, one pack per section and side.
  final String section;

  static String packFor(AppSide side, [String section = 'slang']) => '$section-${side == AppSide.ja ? 'fa' : 'ja'}';

  /// Title of a section for a side (ruby markup on the Japanese side).
  static String titleFor(String section, AppSide side) => switch ((section, side)) {
    ('kinaye', AppSide.fa) => 'کنایه‌های ژاپنی',
    ('kinaye', AppSide.ja) => 'ペルシア語《ご》の慣用句《かんようく》',
    ('proverb', AppSide.fa) => 'ضرب‌المثل‌های ژاپنی',
    ('proverb', AppSide.ja) => 'ペルシア語《ご》のことわざ',
    (_, AppSide.fa) => 'اصطلاحات',
    (_, AppSide.ja) => 'ペルシア語《ご》のスラング',
  };
  @override
  State<SlangScreen> createState() => _SlangScreenState();
}

class _SlangScreenState extends State<SlangScreen> {
  late final SlangStore _store = widget.store ?? SlangStore.instance;
  late final String _packName = widget.initialPack ?? SlangScreen.packFor(AppSideController.I.value, widget.section);
  final _q = TextEditingController();
  String _query = '';
  late String? _cat = widget.initialCat;
  bool _onlyFav = false;
  Timer? _debounce;
  SlangPack? _pack;
  Set<String> _fav = {};
  List<SlangEntry> _shown = const [];
  Object? _error;

  /// Highest entry age the user may see (AgeGroup.maxAge on this side). Until an age group is chosen, explicit
  /// sexual entries (18+) stay hidden and the header offers to choose one.
  int get _maxAge => CourseAge.of(AppSideController.I.value)?.maxAge ?? 14;
  bool get _ageChosen => CourseAge.of(AppSideController.I.value) != null;

  void _onAge() {
    if (mounted) setState(_refilter);
  }

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
    CourseAge.revision.addListener(_onAge);
    unawaited(CourseAge.load().then((_) => _onAge()));
    _load();
    // a newer pack on the server is installed in the background (throttled to twice a day)
    unawaited(_store.checkForUpdates().then(_announce));
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    CourseAge.revision.removeListener(_onAge);
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _onStore() {
    final p = _store.pack(_packName);
    if (!mounted) return;
    setState(() {
      if (p != null) _pack = p;
      _fav = _favNow();
      _refilter();
    });
  }

  Set<String> _favNow() => {for (final e in _pack?.entries ?? const <SlangEntry>[]) if (_store.isFavorite(e.id)) e.id};

  Future<void> _load() async {
    try {
      final p = await _store.load(_packName);
      await _store.favorites();
      if (!mounted) return;
      setState(() {
        _pack = p;
        _error = null;
        _fav = _favNow();
        _refilter();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _announce(List<SlangUpdateResult> r) {
    final up = r.where((x) => x.updated).toList();
    if (up.isEmpty || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('بسته‌ی اصطلاحات به‌روز شد (نسخه‌ی ${faDigits(up.first.version)}).', 'スラング集を更新しました（バージョン${up.first.version}）。'))));
  }

  Future<void> _manualCheck() async {
    final r = await _store.checkForUpdates(force: true);
    if (!mounted) return;
    final up = r.where((x) => x.updated).toList();
    final err = r.map((x) => x.message).whereType<String>().toList();
    final msg = up.isNotEmpty
        ? tr('به‌روز شد: نسخه‌ی ${faDigits(up.first.version)}', '更新しました：バージョン${up.first.version}')
        : err.isNotEmpty
            ? err.first
            : tr('بسته‌ها به‌روز هستند (نسخه‌ی ${faDigits(_pack?.version ?? 0)}).', '最新です（バージョン${_pack?.version ?? 0}）。');
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Packs bigger than this search on a background isolate while typing (the index holds only strings).
  static const asyncSearchFrom = 600;
  int _searchTicket = 0;

  void _refilter() {
    final p = _pack;
    final ticket = ++_searchTicket;
    if (p == null) {
      _shown = const [];
      return;
    }
    final query = _query, cat = _cat, only = _onlyFav ? Set<String>.of(_fav) : null;
    final maxAge = _maxAge;
    if (query.trim().isEmpty || p.entries.length < asyncSearchFrom || !OffMain.enabled) {
      _shown = [for (final i in SlangSearch.filterIndex(p.index, query: query, cat: cat, onlyIds: only)) if (p.entries[i].age <= maxAge) p.entries[i]];
      return;
    }
    // keep the current list on screen; replace it when the isolate answers (stale answers are dropped)
    final ix = p.index;
    slangFilterInBackground(ix, query, cat, only).then((idx) {
      if (!mounted || ticket != _searchTicket || !identical(p, _pack)) return;
      setState(() => _shown = [for (final i in idx) if (p.entries[i].age <= maxAge) p.entries[i]]);
    });
  }

  void _onQuery(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() {
        _query = v;
        _refilter();
      });
    });
  }

  /// True for a Japanese pack (Persian-speaker side): Japanese headwords, Persian UI.
  bool get _ja => _packName.endsWith('-ja');

  @override
  Widget build(BuildContext context) {
    final p = _pack;
    return Scaffold(
      appBar: AppBar(
        title: RubyLabel(SlangScreen.titleFor(_packName.split('-').first, _ja ? AppSide.fa : AppSide.ja)),
        actions: [
          IconButton(
            key: const Key('slang-fav-filter'),
            tooltip: _onlyFav ? tr('همه', 'すべて') : trp('فقط نشان‌شده‌ها', '印《しるし》だけ'),
            icon: AnimatedSwitcher(
              duration: CN.fast,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(_onlyFav ? Icons.star_rounded : Icons.star_outline_rounded, key: ValueKey(_onlyFav), color: _onlyFav ? CN.accent : null),
            ),
            onPressed: () => setState(() {
              _onlyFav = !_onlyFav;
              _refilter();
            }),
          ),
          IconButton(
            key: const Key('slang-quiz'),
            tooltip: tr('آزمونک', 'クイズ'),
            icon: const Icon(Icons.quiz_rounded),
            onPressed: p == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SlangQuizScreen(pack: p, category: _cat, maxAge: _maxAge))),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'update') _manualCheck();
            },
            itemBuilder: (_) => [PopupMenuItem(value: 'update', child: RubyLabel(tr('بررسی به‌روزرسانی بسته‌ها', '更新《こうしん》を確《たし》かめる')))],
          ),
        ],
      ),
      body: DesktopFrame(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: TextField(
              key: const Key('slang-search'),
              controller: _q,
              onChanged: _onQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: _ja ? tr('جستجو: فارسی، کانا، کانجی یا روماجی', 'さがす：ペルシア語・かな・漢字・ローマ字') : 'さがす：ペルシア語・ローマ字・日本語',
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _q.clear();
                          _onQuery('');
                        },
                      ),
              ),
            ),
          ),
          if (p != null)
            _CategoryBar(
              pack: p,
              selected: _cat,
              onSelect: (c) => setState(() {
                _cat = c;
                _refilter();
              }),
            ),
          Expanded(child: _body(p)),
        ]),
      ),
    );
  }

  Widget _body(SlangPack? p) {
    if (_error != null) {
      return EmptyState(icon: Icons.error_outline_rounded, title: tr('بسته‌ی اصطلاحات باز نشد', 'スラング集を開《ひら》けませんでした'), subtitle: '$_error', action: FilledButton(onPressed: _load, child: Text(tr('دوباره', 'もう一度'))));
    }
    if (p == null) return const Center(child: CNLoader());
    if (_shown.isEmpty) {
      return EmptyState(
        icon: _onlyFav ? Icons.star_outline_rounded : Icons.search_off_rounded,
        title: _onlyFav ? tr('هنوز چیزی نشان نکرده‌اید', 'まだ印《しるし》がありません') : tr('چیزی پیدا نشد', '見《み》つかりませんでした'),
        subtitle: _onlyFav
            ? tr('روی ستاره‌ی هر اصطلاح بزنید.', '言葉《ことば》の星《ほし》をタップしてください。')
            : tr('با کانا، روماجی یا معنی فارسی هم می‌شود گشت.', 'ローマ字《じ》や日本語《にほんご》の意味《いみ》でも探《さが》せます。'),
      );
    }
    final wide = isWideLayout(context);
    return ListView.builder(
      key: const Key('slang-list'),
      padding: cnPagePadding(context, top: 6),
      itemCount: _shown.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          final hidden = p.entries.length - p.visibleFor(_maxAge).length;
          return _PackHeader(
            pack: p,
            shown: _shown.length,
            hiddenByAge: hidden,
            onChooseAge: _ageChosen
                ? null
                : () async {
                    final side = AppSideController.I.value;
                    final g = await showAgeGate(context, side);
                    if (g != null) await CourseAge.set(side, g);
                  },
          );
        }
        final e = _shown[i - 1];
        final tile = _SlangTile(
          key: ValueKey(e.id),
          entry: e,
          ja: _ja,
          isNew: e.isNewIn(p),
          favorite: _fav.contains(e.id),
          onFavorite: () async {
            await _store.toggleFavorite(e.id);
            if (mounted) setState(() => _fav = _favNow());
          },
          onTap: () => showSlangDetail(context, e, pack: p, wide: wide),
        );
        // entrance animation only for the first screenful (long lists never wait for animations)
        return i <= 10 ? _StaggerIn(index: i, child: tile) : tile;
      },
    );
  }
}

/// A label in the slang screens: Japanese with ruby markup is drawn by [RubyLabel] (kanji stay tight, readings
/// above); anything else (Persian, plain Japanese) is a plain Text.
Widget slangLabel(String t, {Key? key, double size = 13, FontWeight? weight, Color? color}) => rubyPieces(t).any((p) => p.$2 != null)
    ? RubyLabel(t, key: key, style: JaText.style(size: size, weight: weight ?? FontWeight.w500, color: color).copyWith(height: 1.5))
    : BidiText(t, key: key, style: TextStyle(fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.5)); // direction from the text; Latin (JMdict) runs isolated

/// Entrance (fade + rise) for the first screenful of a list, delayed by its index. Unlike flutter_animate's delay
/// (an uncancellable Future), the delay is a Timer that is cancelled when the tile goes away, so a fast scroll or
/// leaving the screen never leaves a timer behind. Plain under reduced motion.
class _StaggerIn extends StatefulWidget {
  const _StaggerIn({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<_StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<_StaggerIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _fade = CurvedAnimation(parent: _c, curve: const Interval(0, 420 / 520, curve: Curves.easeOutCubic));
  late final Animation<Offset> _rise = Tween(begin: const Offset(0, 0.18), end: Offset.zero).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
  Timer? _delay;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (CN.reduceMotion(context)) {
      _c.value = 1;
      return;
    }
    final ms = math.min(widget.index * 35, 420);
    if (ms == 0) {
      _c.forward();
    } else {
      _delay = Timer(Duration(milliseconds: ms), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _fade, child: SlideTransition(position: _rise, child: widget.child));
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({required this.pack, required this.selected, required this.onSelect});
  final SlangPack pack;
  final String? selected;
  final ValueChanged<String?> onSelect;
  @override
  Widget build(BuildContext context) {
    final items = <(String?, String, int)>[
      (null, pack.lang == 'ja' ? tr('همه', '全部') : 'すべて', pack.entries.length),
      for (final c in pack.categories) (c.id, pack.lang == 'ja' ? c.fa : c.ja, pack.count(c.id)),
    ];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        key: const Key('slang-categories'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (id, label, n) = items[i];
          final sel = id == selected;
          return _CatChip(key: Key('slang-cat-${id ?? 'all'}'), label: label, count: n, selected: sel, onTap: () => onSelect(id));
        },
      ),
    );
  }
}

class _CatChip extends StatelessWidget {
  const _CatChip({super.key, required this.label, required this.count, required this.selected, required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final fg = selected ? CN.onPrimary : CN.text;
    return AnimatedContainer(
      duration: CN.fast,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? CN.primary : CN.surfaceHigh,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: selected ? CN.primary : CN.border),
        boxShadow: selected ? [BoxShadow(color: CN.primary.withValues(alpha: 0.3), blurRadius: 10)] : const [],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label, key: const Key('slang-cat-label'), style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(width: 6),
              Text(faDigits(count), style: TextStyle(color: fg.withValues(alpha: 0.8), fontSize: 11.5)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PackHeader extends StatelessWidget {
  const _PackHeader({required this.pack, required this.shown, this.hiddenByAge = 0, this.onChooseAge});
  final SlangPack pack;
  final int shown;

  /// Entries above the user's age group (not shown); [onChooseAge] is set while no age group is chosen.
  final int hiddenByAge;
  final VoidCallback? onChooseAge;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Container(
      key: const Key('slang-notice'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CN.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: CN.border),
      ),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, size: 18, color: CN.accentText),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pack.lang == 'ja' ? tr('${faDigits(shown)} از ${faDigits(pack.entries.length)} · نسخه‌ی ${faDigits(pack.version)}', '${pack.entries.length} 個中 $shown 個・バージョン ${pack.version}') : '$shown / ${pack.entries.length}語・バージョン${pack.version}', style: TextStyle(fontSize: 11.5, color: CN.textDim, height: 1.5)),
            // honest counts: how many entries have a meaning from a source and how many only the AI explanation
            if (pack.aiOnlyCount > 0)
              Text(
                pack.lang == 'ja'
                    ? tr('${faDigits(pack.sourcedCount)} با معنی از منبع، ${faDigits(pack.aiOnlyCount)} فقط با توضیح هوش مصنوعی', '出典の意味あり ${pack.sourcedCount}・AIの説明だけ ${pack.aiOnlyCount}')
                    : '出典の意味あり ${pack.sourcedCount}・AIの説明だけ ${pack.aiOnlyCount}',
                key: const Key('slang-counts'),
                style: TextStyle(fontSize: 11.5, color: CN.textDim, height: 1.5, fontWeight: FontWeight.w700),
              ),
            pack.noticeIsJa
                ? RubyLabel(pack.notice, style: JaText.style(size: 12, color: CN.textDim).copyWith(height: 1.5))
                : Text(pack.notice, style: TextStyle(fontSize: 11.5, color: CN.textDim, height: 1.5)),
            if (hiddenByAge > 0) ...[
              const SizedBox(height: 4),
              RubyLabel(
                pack.lang == 'ja'
                    ? tr('${faDigits(hiddenByAge)} مورد مخصوص بزرگسالان (۱۸+) پنهان است.', '大人向《おとなむ》け（18歳以上《さいいじょう》）の $hiddenByAge 語《ご》はかくしています。')
                    : '大人向《おとなむ》け（18歳以上《さいいじょう》）の $hiddenByAge 語《ご》はかくしています。',
                key: const Key('slang-age-hidden'),
                style: TextStyle(fontSize: 11.5, color: CN.textDim, height: 1.5),
              ),
              if (onChooseAge != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const Key('slang-choose-age'),
                    onPressed: onChooseAge,
                    child: RubyLabel(pack.lang == 'ja' ? tr('انتخاب گروه سنی', '年齢《ねんれい》グループを選《えら》ぶ') : '年齢《ねんれい》グループを選《えら》ぶ'),
                  ),
                ),
            ],
          ]),
        ),
      ]),
    ),
  );
}

class _SlangTile extends StatelessWidget {
  const _SlangTile({super.key, required this.entry, required this.ja, required this.favorite, required this.onFavorite, required this.onTap, this.isNew = false});
  final SlangEntry entry;
  final bool ja;

  /// Added in the pack's newest batch: a «جدید» (Persian UI) / 「新」 (Japanese UI) badge next to the headword.
  final bool isNew;
  final bool favorite;
  final VoidCallback onFavorite, onTap;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final sub = ja ? '${e.reading == e.word ? '' : '${e.reading} · '}${e.romaji}' : e.finglish;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PressableCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ja
                    ? Text(e.word, key: const Key('slang-word'), style: JaText.style(size: 20, weight: FontWeight.w800, color: CN.text))
                    : Text(e.word, key: const Key('slang-word'), textDirection: TextDirection.rtl, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: CN.text)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: CN.textDim, fontWeight: FontWeight.w600)),
                if (isNew) NewBadge(ja: !ja),
              ]),
              const SizedBox(height: 4),
              ja
                  ? Text(e.meaning, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: TextStyle(fontSize: 14, color: CN.text, height: 1.45))
                  : e.meaning.isNotEmpty
                      ? Text(e.meaning, maxLines: 2, overflow: TextOverflow.ellipsis, style: JaText.style(size: 13.5, color: CN.text))
                      : e.faMeaning.isNotEmpty
                          // the source's Persian explanation (no Japanese meaning in any source)
                          ? Text(e.faMeaning, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: TextStyle(fontSize: 13.5, color: CN.textDim, height: 1.45))
                          : Row(children: [
                              Icon(Icons.auto_awesome_rounded, size: 14, color: CN.textDim),
                              const SizedBox(width: 4),
                              Text('意味はAIの説明で', key: const Key('slang-ai-only'), style: JaText.style(size: 12.5, color: CN.textDim)),
                            ]),
              const SizedBox(height: 6),
              _RegisterRow(entry: e, ja: ja),
            ]),
          ),
          Column(mainAxisSize: MainAxisSize.min, children: [
            SpeakButton(size: 36, tooltip: ja ? tr('شنیدن', '聞く') : '聞く', request: () => ja ? slangJa(e, e.spokenWord, 'w') : slangFa(e, e.word, 'w')),
            const SizedBox(height: 8),
            IconButton(
              key: Key('slang-star-${e.id}'),
              visualDensity: VisualDensity.compact,
              tooltip: favorite ? tr('برداشتن نشان', '印を外す') : tr('نشان کردن', '印をつける'),
              onPressed: onFavorite,
              icon: AnimatedSwitcher(
                duration: CN.fast,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: Icon(favorite ? Icons.star_rounded : Icons.star_outline_rounded, key: ValueKey(favorite), color: favorite ? CN.accent : CN.textDim),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// «جدید» / 「新」: an entry added in the pack's newest batch (accent outline, text in the theme's text colour → AA).
class NewBadge extends StatelessWidget {
  const NewBadge({super.key, required this.ja});

  /// true = Japanese UI (「新」), false = Persian UI («جدید»).
  final bool ja;
  @override
  Widget build(BuildContext context) => Container(
    key: const Key('slang-new'),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
    decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.accent, width: 1.2)),
    child: Text(ja ? '新' : 'جدید', style: ja ? JaText.style(size: 11, weight: FontWeight.w800, color: CN.text) : TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: CN.text)),
  );
}

/// Register chips: text in the theme's text colour, a small dot in a token colour (contrast stays AA in every theme).
class _RegisterRow extends StatelessWidget {
  const _RegisterRow({required this.entry, required this.ja});
  final SlangEntry entry;
  final bool ja;
  Color _dot(String r) => switch (r) {
    'vulgar' || 'sexual' || 'offensive' || 'insult' => CN.error,
    'rude' || 'angry' => CN.warning,
    'cheerful' || 'playful' => CN.success,
    'flirty' => CN.accent,
    _ => CN.textFaint,
  };
  @override
  Widget build(BuildContext context) {
    final labels = ja ? kRegisterFa : kRegisterJa;
    return Wrap(spacing: 6, runSpacing: 4, children: [
      for (final r in entry.register)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.border)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 7, height: 7, decoration: BoxDecoration(color: _dot(r), shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(labels[r] ?? r, style: TextStyle(fontSize: 11, color: CN.text, fontWeight: FontWeight.w600)),
          ]),
        ),
      if (entry.isDated)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.border)),
          child: Text(ja ? tr('قدیمی', '古い言い方') : '古い', style: TextStyle(fontSize: 11, color: CN.textDim, fontWeight: FontWeight.w600)),
        ),
      if (entry.dialect.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.border)),
          child: Text(entry.lang == 'ja' ? tr('لهجه‌ی ${entry.dialect.join('، ')}', '${entry.dialect.join('、')}の方言') : '${entry.dialect.join('・')}方言', style: TextStyle(fontSize: 11, color: CN.text, fontWeight: FontWeight.w600)),
        ),
    ]);
  }
}

/// Full entry: word, reading/romaji or Finglish, meaning, register, example with translation, audio for every part,
/// era, sources.
Future<void> showSlangDetail(BuildContext context, SlangEntry e, {required SlangPack pack, bool wide = false}) {
  final body = SlangDetail(entry: e, pack: pack);
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: CN.surface,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720), child: body),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: CN.surface,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.95,
      builder: (_, sc) => SlangDetail(entry: e, pack: pack, controller: sc),
    ),
  );
}

class SlangDetail extends StatelessWidget {
  const SlangDetail({super.key, required this.entry, required this.pack, this.controller});
  final SlangEntry entry;
  final SlangPack pack;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final ja = e.lang == 'ja';
    final cat = pack.category(e.cat);
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: slangLabel(t, size: 12.5, weight: FontWeight.w800, color: CN.accentText),
    );
    Widget jaText(String t, {double size = 16}) => Text(t, style: JaText.style(size: size, color: CN.text));
    // Persian content is always laid out right-to-left (punctuation at the right end) even inside the Japanese side's LTR UI
    Widget faText(String t, {double size = 15}) => FaKaraokeText(t, style: TextStyle(fontSize: size, color: CN.text, height: 1.6));
    return ListView(
      key: const Key('slang-detail'),
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ja
                  ? Text(e.word, style: JaText.style(size: 32, weight: FontWeight.w800, color: CN.text))
                  : Text(e.word, textDirection: TextDirection.rtl, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: CN.text)),
              const SizedBox(height: 2),
              if (ja) ...[
                if (e.reading != e.word) Text(e.reading, key: const Key('slang-reading'), style: JaText.style(size: 15, color: CN.textDim)),
                Text(e.romaji, key: const Key('slang-romaji'), style: TextStyle(fontSize: 15, color: CN.textDim, fontWeight: FontWeight.w600)),
              ] else if (e.finglish.isNotEmpty)
                Text(e.finglish, key: const Key('slang-finglish'), style: TextStyle(fontSize: 15, color: CN.textDim, fontWeight: FontWeight.w600)),
            ]),
          ),
          SpeakButton(size: 48, tooltip: ja ? tr('شنیدن واژه', '言葉を聞く') : '言葉を聞く', request: () => ja ? slangJa(e, e.spokenWord, 'w') : slangFa(e, e.word, 'w')),
          // proverbs, kinaye and multi-word expressions are sentences: their DNA shows every piece
          if (e.section == 'proverb' || e.section == 'kinaye' || e.word.trim().contains(' ')) DnaButton(e.word, key: const Key('slang-word-dna'), size: 44),
        ]).animate().fadeIn(duration: 260.ms).slideY(begin: 0.08, end: 0, duration: 320.ms, curve: Curves.easeOutCubic),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (cat != null) TagChip(ja ? cat.fa : cat.ja, key: const Key('slang-detail-cat'), color: CN.textDim, icon: Icons.folder_open_rounded),
          TagChip(
            e.isDated ? (ja ? tr('قدیمی (${e.era == 'obsolete' ? 'منسوخ' : 'کم‌کاربرد'})', '古い（${e.era == 'obsolete' ? '使われなくなった' : 'あまり使わない'}）') : '古い') : (ja ? tr('هنوز رایج', '今も使う') : '現役'),
            color: CN.textDim,
            icon: e.isDated ? Icons.history_rounded : Icons.check_circle_outline_rounded,
          ),
        ]),
        _RegisterRow(entry: e, ja: ja).animate().fadeIn(delay: 60.ms, duration: 260.ms),
        if (e.literal.isNotEmpty) ...[
          label(ja ? tr('معنی کلمه‌به‌کلمه', '言葉どおりの意味') : '言葉《ことば》どおりの意味《いみ》'),
          Container(
            key: const Key('slang-literal'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.border)),
            child: ja ? faText('«${e.literal}»', size: 15) : RubyLabel(e.literalRuby.isEmpty ? e.literal : e.literalRuby, style: JaText.style(size: 15, color: CN.textDim).copyWith(height: 1.5)),
          ),
        ],
        if (e.meaning.isNotEmpty) ...[
        label(e.literal.isNotEmpty ? (ja ? tr('معنی واقعی', '本当の意味') : '本当《ほんとう》の意味《いみ》') : (ja ? tr('معنی', '意味') : '意味')),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ja ? faText(e.meaning, size: 16) : RubyLabel(e.meaningRuby.isEmpty ? e.meaning : e.meaningRuby, style: JaText.style(size: 16).copyWith(height: 1.5))),
          if (ja) FaSpeakButton(e.meaning, size: 30) else SpeakButton(size: 30, request: () => slangJa(e, e.meaning, 'm')),
        ]),
        ],
        if (e.faMeaning.isNotEmpty) ...[
          label(ja ? tr('معنی از منبع (فارسی)', '出典の説明（ペルシア語）') : '出典《しゅってん》の説明《せつめい》（ペルシア語《ご》）'),
          Container(
            key: const Key('slang-fa-meaning'),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: faText(e.faMeaning, size: 15.5)),
                FaSpeakButton(e.faMeaning, size: 30),
              ]),
              if (e.faMeaningSrc != null) ...[
                const SizedBox(height: 4),
                BidiText('${e.faMeaningSrc!.name} — ${e.faMeaningSrc!.ref ?? ''}', key: const Key('slang-fa-meaning-src'), style: TextStyle(fontSize: 11, color: CN.textFaint)),
                Text(ja ? tr('عین عبارت منبع (فقط املا امروزی شده).', '出典の文のまま（つづりだけ今の書き方）。') : '出典の文のまま（つづりだけ今の書き方）。',
                    style: TextStyle(fontSize: 11, color: CN.textFaint)),
              ],
            ]),
          ),
        ],
        if (e.section != 'slang') _EquivBox(entry: e, ja: ja),
        if (e.glossEn.isNotEmpty) Text('EN: ${e.glossEn.join('; ')}', style: TextStyle(fontSize: 12, color: CN.textFaint)),
        if (e.meaningSrc == 'none')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: RubyLabel(
                e.faMeaning.isEmpty
                    ? 'この言葉《ことば》の意味《いみ》は、出典《しゅってん》に書《か》かれていません。下《した》の「AIで意味《いみ》を見《み》る」で説明《せつめい》を読《よ》めます。'
                    : '日本語《にほんご》の意味《いみ》は出典《しゅってん》にありません。上《うえ》はペルシア語《ご》の出典《しゅってん》の説明《せつめい》です。',
                key: const Key('slang-meaning-none'),
                style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          )
        else if (e.meaningSrc != 'editor')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: ja
                ? BidiText(tr('این معنی را از روی تعریف JMdict (منبع پایین) به فارسی ساده نوشته‌ایم؛ ترجمه‌ی ماشینی نیست.',
                        'この意味は JMdict の定義（下の出典）をもとにペルシア語で書いたものです。機械翻訳ではありません。'),
                    key: const Key('slang-meaning-src'), style: TextStyle(fontSize: 11, color: CN.textFaint))
                : RubyLabel('この意味《いみ》は、下《した》の出典《しゅってん》の説明《せつめい》をもとに、やさしい日本語《にほんご》で書《か》きました。機械翻訳《きかいほんやく》ではありません。',
                    key: const Key('slang-meaning-src'), style: TextStyle(fontSize: 11, color: CN.textFaint)),
          ),
        IdiomAiBox(entry: e, persianUi: ja),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: AskAiButton(
              item: AssistantContext(
                kind: e.section,
                title: e.word,
                text: [
                  if (e.reading.isNotEmpty && e.reading != e.word) e.reading,
                  if (e.faMeaning.isNotEmpty) e.faMeaning else if (e.meaning.isNotEmpty) e.meaning,
                ].join('\n'),
              ),
            ),
          ),
        ),
        if (e.hasExample) ...[
        label(ja ? tr('مثال', '例') : '例文'),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: ja ? RubyLabel(e.exJaRuby.isEmpty ? e.exWord : e.exJaRuby, style: JaText.style(size: 17).copyWith(height: 1.5)) : faText(e.exWord, size: 16)),
              ja ? SpeakButton(size: 34, request: () => slangJa(e, e.exWord, 'ex')) : FaSpeakButton(e.exWord, size: 34),
              DnaButton(e.exWord, key: const Key('slang-ex-dna'), size: 34),
            ]),
            if (e.exGloss.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: ja ? faText(e.exGloss) : RubyLabel(e.exJaRuby.isEmpty ? e.exGloss : e.exJaRuby, style: JaText.style(size: 15).copyWith(height: 1.5))),
              ja ? FaSpeakButton(e.exGloss, size: 30) : SpeakButton(size: 30, request: () => slangJa(e, e.exGloss, 'exg')),
              DnaButton(e.exGloss, size: 30),
            ]),
            ],
            const SizedBox(height: 6),
            Text(
              e.exSrc.startsWith('tatoeba:')
                  ? (ja ? tr('مثال از Tatoeba (جمله‌ی ${e.exSrc.substring(8)})، CC BY 2.0 FR', '例文：Tatoeba（文 ${e.exSrc.substring(8)}）、CC BY 2.0 FR') : '例文: Tatoeba #${e.exSrc.substring(8)} (CC BY 2.0 FR)')
                  : (ja ? tr('مثال نوشته‌شده برای کریمسون نوآر', 'Crimson Noir のために書いた例文') : '例文: Crimson Noir 作成'),
              style: TextStyle(fontSize: 11, color: CN.textFaint),
            ),
          ]),
        ).animate().fadeIn(delay: 90.ms, duration: 300.ms),
        ],
        if (e.alts.isNotEmpty) ...[
          label(ja ? tr('شکل‌های دیگر', 'ほかの形') : '別の書き方'),
          Wrap(spacing: 8, runSpacing: 4, children: [for (final a in e.alts) ja ? jaText(a, size: 14) : faText(a, size: 14)]),
        ],
        label(ja ? tr('منبع', '出典') : '出典'),
        for (final s in e.sources)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            // direction from the text (a Persian source name with a Persian licence reads right-to-left)
            child: BidiText(
              '• ${s.name}${s.ref == null ? '' : ' — ${s.ref}'}${s.license == null ? '' : ' (${s.license})'}',
              style: TextStyle(fontSize: 12, color: CN.textDim),
            ),
          ),
        if (ja && e.readingCheck.isNotEmpty) BidiText(readingCheckFa(e.readingCheck), key: const Key('slang-reading-check'), style: TextStyle(fontSize: 11, color: CN.textFaint)),
        if (!ja && e.finglishBasis.isNotEmpty)
          Text(e.finglishBasis == 'wiktionary' ? tr('فینگلیش همان تلفظی است که ویکی‌واژه نوشته.', 'ローマ字読みは Wiktionary に書かれた発音のままです。') : tr('فینگلیش طبق تلفظ روزمره‌ی تهرانی است.', 'ローマ字読みは、テヘランのふだんの発音に合わせています。'), style: TextStyle(fontSize: 11, color: CN.textFaint)),
        if (ja && e.eraBasis.isNotEmpty) BidiText(eraBasisFa(e), style: TextStyle(fontSize: 11, color: CN.textFaint)),
      ],
    );
  }
}

/// The closest expression in the learner's own language: a Persian proverb/idiom for a Japanese entry, a Japanese
/// one (JMdict text + verified reading) for a Persian entry, or a plain «there is none».
class _EquivBox extends StatelessWidget {
  const _EquivBox({required this.entry, required this.ja});
  final SlangEntry entry;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    final q = entry.equiv;
    final proverb = entry.section == 'proverb';
    if (q == null && !proverb) return const SizedBox.shrink();
    final title = ja ? (proverb ? 'مثل همسان در فارسی' : 'کنایه‌ی همسان در فارسی') : (proverb ? '近《ちか》い日本語《にほんご》のことわざ' : '近《ちか》い日本語《にほんご》の言《い》い方《かた》');
    Widget body;
    if (q == null) {
      body = slangLabel(ja ? 'معادلی که در منابع ما ثبت شده باشد پیدا نشد.' : '出典《しゅってん》で確《たし》かめられた日本語《にほんご》の表現《ひょうげん》は見《み》つかりませんでした。',
          size: 13, color: CN.textDim);
    } else if (q.none) {
      body = slangLabel(ja ? 'در فارسی مثل دقیقاً همسانی ندارد.' : '日本語《にほんご》にぴったりの表現《ひょうげん》はありません。', key: const Key('slang-equiv-none'),
          size: 13.5, color: CN.textDim);
    } else if (ja) {
      body = Row(children: [
        Expanded(child: Text(q.text, key: const Key('slang-equiv'), textDirection: TextDirection.rtl, style: TextStyle(fontSize: 16, color: CN.text, height: 1.6, fontWeight: FontWeight.w700))),
        FaSpeakButton(q.text, size: 30),
      ]);
    } else {
      body = Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(q.text, key: const Key('slang-equiv'), style: JaText.style(size: 18, weight: FontWeight.w700, color: CN.text)),
            if (q.reading.isNotEmpty && q.reading != q.text) Text(q.reading, style: JaText.style(size: 13, color: CN.textDim)),
            if (q.glossEn.isNotEmpty) Text('EN: ${q.glossEn.join('; ')}', style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          ]),
        ),
        SpeakButton(size: 30, request: () => slangJa(entry, q.reading.isNotEmpty ? q.reading : q.text, 'eq')),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: slangLabel(title, size: 12.5, weight: FontWeight.w800, color: CN.accentText),
      ),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.border)),
        child: body,
      ),
      if (q != null && !q.none && q.src.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: slangLabel(
            ja
                ? (q.src == 'wq'
                    ? 'این مثل در ویکی‌گفتاورد (ضرب‌المثل‌های فارسی) ثبت شده.'
                    : q.src == 'enwikt-tr'
                        ? 'هر دو در ویکی‌واژه‌ی انگلیسی ترجمه‌ی یک مثل انگلیسی («${q.via}») آمده‌اند.'
                        : 'این مثل در ویکی‌واژه‌ی انگلیسی ثبت شده.')
                : (q.src == 'enwikt-tr' ? '出典《しゅってん》: Wiktionary「${q.via}」の訳《やく》' : '出典《しゅってん》: ${q.src}'),
            size: 11,
            color: CN.textFaint,
          ),
        ),
    ]);
  }
}

/// Plain-words note on where the reading comes from.
String readingCheckFa(String code) => switch (code) {
  'jmdict+furigana' => tr('خوانش از واژه‌نامه‌ی ژاپنی JMdict است و یک بار دیگر هم چک شده.', '読みは日本語の辞書 JMdict からで、もう一度確かめてあります。'),
  'kana' => tr('این واژه با کانا نوشته شده؛ همان‌طور که نوشته شده خوانده می‌شود.', 'この言葉はかなで書かれているので、書いてあるとおりに読みます。'),
  _ => tr('خوانش از واژه‌نامه‌ی ژاپنی JMdict است.', '読みは日本語の辞書 JMdict からです。'),
};

/// Plain-words note on whether the word is still used.
String eraBasisFa(SlangEntry e) => e.isDated
    ? tr('واژه‌نامه‌ی JMdict این را قدیمی می‌داند؛ امروز کم شنیده می‌شود.', 'JMdict ではこれは古い言葉です。今はあまり聞きません。')
    : tr('واژه‌نامه‌ی JMdict آن را قدیمی ندانسته؛ یعنی هنوز به کار می‌رود.', 'JMdict では古い言葉とされていません。今も使われています。');

/// Multiple-choice drill over a pack (or one category): headword → meaning and meaning → headword, 10 questions,
/// audio on every question.
class SlangQuizScreen extends StatefulWidget {
  const SlangQuizScreen({super.key, required this.pack, this.category, this.seed, this.maxAge = 14});
  final SlangPack pack;
  final String? category;

  /// Entries above this age (AgeGroup.maxAge) never appear in the quiz.
  final int maxAge;
  final int? seed;
  @override
  State<SlangQuizScreen> createState() => _SlangQuizScreenState();
}

class SlangQuestion {
  SlangQuestion(this.entry, this.choices, this.answer, this.reverse);
  final SlangEntry entry;
  final List<SlangEntry> choices;
  final int answer;

  /// false: show the headword, pick the meaning; true: show the meaning, pick the headword.
  final bool reverse;
}

/// Builds [n] questions with 4 distinct choices each (distractors from the same category when it has enough).
List<SlangQuestion> buildSlangQuiz(List<SlangEntry> pool, List<SlangEntry> all, {int n = 10, int? seed}) {
  final rnd = math.Random(seed);
  // entries without a meaning from a source (AI-only rows) cannot be quiz answers or distractors
  final withMeaning = all.where((e) => e.meaning.trim().isNotEmpty).toList();
  final src = [...pool.where((e) => e.meaning.trim().isNotEmpty)]..shuffle(rnd);
  final out = <SlangQuestion>[];
  for (final e in src.take(n)) {
    final same = withMeaning.where((x) => x.cat == e.cat && x.id != e.id && x.meaning != e.meaning && x.word != e.word).toList()..shuffle(rnd);
    final other = withMeaning.where((x) => x.cat != e.cat && x.meaning != e.meaning && x.word != e.word).toList()..shuffle(rnd);
    final distract = <SlangEntry>[];
    for (final x in [...same, ...other]) {
      if (distract.length == 3) break;
      if (distract.any((d) => d.word == x.word || d.meaning == x.meaning)) continue;
      distract.add(x);
    }
    if (distract.length < 3) continue;
    final choices = [e, ...distract]..shuffle(rnd);
    out.add(SlangQuestion(e, choices, choices.indexOf(e), rnd.nextBool()));
  }
  return out;
}

class _SlangQuizScreenState extends State<SlangQuizScreen> {
  late List<SlangQuestion> _qs;
  int _i = 0, _score = 0;
  int? _picked;

  @override
  void initState() {
    super.initState();
    _new();
  }

  void _new() {
    final pool = widget.category == null ? widget.pack.entries : widget.pack.entries.where((e) => e.cat == widget.category).toList();
    _qs = buildSlangQuiz(pool.where((e) => e.age <= widget.maxAge).toList(), widget.pack.visibleFor(widget.maxAge), seed: widget.seed);
    _i = 0;
    _score = 0;
    _picked = null;
  }

  void _pick(int k) {
    if (_picked != null) return;
    setState(() {
      _picked = k;
      if (k == _qs[_i].answer) _score++;
    });
  }

  void _next() => setState(() {
    _i++;
    _picked = null;
  });

  @override
  Widget build(BuildContext context) {
    final ja = widget.pack.lang == 'ja';
    final cat = widget.category == null ? null : widget.pack.category(widget.category!);
    return Scaffold(
      appBar: AppBar(title: Text(ja ? (cat == null ? tr('آزمونک اصطلاحات', 'スラングのクイズ') : tr('آزمونک: ${cat.fa}', 'クイズ：${cat.fa}')) : (cat == null ? 'スラング・クイズ' : 'クイズ：${cat.ja}'))),
      body: DesktopFrame(
        child: _qs.isEmpty
            ? EmptyState(icon: Icons.quiz_outlined, title: ja ? tr('برای آزمونک واژه‌ی کافی نیست', 'クイズに使える言葉が足りません') : 'クイズにできる言葉が足りません')
            : _i >= _qs.length
                ? _result()
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: c),
                    ),
                    child: _question(_qs[_i], ja, key: ValueKey(_i)),
                  ),
      ),
    );
  }

  Widget _result() => Center(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(_score >= _qs.length * 0.7 ? Icons.emoji_events_rounded : Icons.school_rounded, size: 72, color: CN.accent)
          .animate()
          .scale(begin: const Offset(0.6, 0.6), end: const Offset(1, 1), duration: 420.ms, curve: Curves.elasticOut),
      const SizedBox(height: 12),
      Text(widget.pack.lang == 'ja' ? tr('${faDigits(_score)} از ${faDigits(_qs.length)}', '${_qs.length} 問中 $_score 問') : '$_score / ${_qs.length}', key: const Key('slang-quiz-score'), style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: CN.text)),
      const SizedBox(height: 18),
      FilledButton.icon(onPressed: () => setState(_new), icon: const Icon(Icons.refresh_rounded), label: Text(tr('دوباره', 'もう一度'))),
    ]),
  );

  Widget _question(SlangQuestion q, bool ja, {Key? key}) {
    final e = q.entry;
    // prompt side
    final promptIsHead = !q.reverse;
    String shown(SlangEntry x, bool head) => head ? x.word : x.meaning;
    final promptJa = promptIsHead ? ja : !ja;
    return ListView(
      key: key,
      padding: cnPagePadding(context, top: 12),
      children: [
        CNProgress(value: (_i + 1) / _qs.length, color: CN.primary, backgroundColor: CN.surfaceHigh, minHeight: 6, borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: 18),
        Text(promptIsHead ? (ja ? tr('معنی این اصطلاح چیست؟', 'この言い方の意味は？') : 'この言葉の意味は？') : (ja ? tr('کدام اصطلاح این معنی را دارد؟', 'この意味の言い方はどれ？') : 'この意味の言葉はどれ？'),
            style: TextStyle(fontSize: 14, color: CN.textDim, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: CN.card(),
          child: Row(children: [
            Expanded(
              child: promptJa
                  ? Text(shown(e, promptIsHead), key: const Key('slang-quiz-prompt'), style: JaText.style(size: promptIsHead ? 30 : 17, weight: FontWeight.w800, color: CN.text))
                  : Text(shown(e, promptIsHead), key: const Key('slang-quiz-prompt'), style: TextStyle(fontSize: promptIsHead ? 26 : 16, fontWeight: FontWeight.w800, color: CN.text, height: 1.5)),
            ),
            if (promptIsHead)
              SpeakButton(size: 44, request: () => ja ? slangJa(e, e.spokenWord, 'qz') : slangFa(e, e.word, 'qz'))
            else if (promptJa)
              SpeakButton(size: 40, request: () => slangJa(e, e.meaning, 'qzm'))
            else
              FaSpeakButton(e.meaning, size: 40),
          ]),
        ),
        const SizedBox(height: 16),
        for (var k = 0; k < q.choices.length; k++) _choice(q, k, promptIsHead ? !ja : ja),
        if (_picked != null) ...[
          const SizedBox(height: 10),
          Text(
            ja ? '${e.word}${e.reading != e.word ? '（${e.reading}）' : ''} ${e.romaji}: ${e.meaning}' : '${e.word}${e.finglish.isEmpty ? '' : ' (${e.finglish})'}: ${e.meaning}',
            style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.5),
          ).animate().fadeIn(duration: 240.ms),
          const SizedBox(height: 12),
          FilledButton(key: const Key('slang-quiz-next'), onPressed: _next, child: Text(_i + 1 < _qs.length ? tr('بعدی', '次へ') : tr('نتیجه', '結果'))),
        ],
      ],
    );
  }

  Widget _choice(SlangQuestion q, int k, bool choiceJa) {
    final x = q.choices[k];
    final text = q.reverse ? x.word : x.meaning;
    final picked = _picked != null;
    final correct = k == q.answer;
    final mine = _picked == k;
    final border = !picked
        ? CN.border
        : correct
            ? CN.success
            : mine
                ? CN.error
                : CN.border;
    final icon = !picked ? null : correct ? Icons.check_circle_rounded : mine ? Icons.cancel_rounded : null;
    final w = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: CN.fast,
        decoration: BoxDecoration(
          color: CN.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border, width: picked && (correct || mine) ? 2.4 : 1),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('slang-choice-$k'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _pick(k),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(
                  child: choiceJa
                      ? Text(text, style: JaText.style(size: q.reverse ? 20 : 15, color: CN.text))
                      : Text(text, style: TextStyle(fontSize: q.reverse ? 18 : 14.5, color: CN.text, height: 1.45)),
                ),
                if (icon != null) Icon(icon, color: correct ? CN.success : CN.error),
              ]),
            ),
          ),
        ),
      ),
    );
    if (picked && mine && !correct) return w.animate().shakeX(hz: 4, amount: 4, duration: 360.ms);
    if (picked && correct) return w.animate().scaleXY(begin: 0.98, end: 1, duration: 240.ms);
    return w;
  }
}

/// The Academy / home entry point (also used by the router).
void openSlang(BuildContext context) => context.push('/slang');

/// [SlangSearch.filterIndex] on a background isolate. Top-level so the isolate closure holds only these values
/// (inside the screen's State the closure context would also hold the State itself, which cannot be sent).
Future<List<int>> slangFilterInBackground(SlangIndex ix, String query, String? cat, Set<String>? only) =>
    OffMain.run(() => SlangSearch.filterIndex(ix, query: query, cat: cat, onlyIds: only), debugName: 'cn-slang-search');
