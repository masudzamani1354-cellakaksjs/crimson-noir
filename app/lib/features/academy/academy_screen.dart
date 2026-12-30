import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../dictionary/dict_db.dart';
import '../dictionary/dict_widgets.dart';
import '../dictionary/user_store.dart';
import 'character_detail_screen.dart';
import 'kana_data.dart';
import 'pronounce.dart';

/// Hiragana / Katakana gojūon grid, or Kanji browsing by JLPT level with search.
class AcademyScreen extends StatelessWidget {
  const AcademyScreen({super.key, required this.script});
  final String script; // hiragana | katakana | kanji

  String get _title => switch (script) {
    'katakana' => 'آکادمی کاتاکانا',
    'kanji' => 'آکادمی کانجی',
    _ => 'آکادمی هیراگانا',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_title), actions: const [VoiceMenuButton()]),
      body: script == 'kanji'
          ? DictGate(
              builder: (c, db, user) => _KanjiBrowser(db: db, user: user),
            )
          : _KanaGrid(script: script),
    );
  }
}

// =============================================================================================
// Kana

class _KanaGrid extends StatefulWidget {
  const _KanaGrid({required this.script});
  final String script;
  @override
  State<_KanaGrid> createState() => _KanaGridState();
}

class _KanaGridState extends State<_KanaGrid> {
  Map<String, int> _scores = const {};
  UserStore? _user;

  @override
  void initState() {
    super.initState();
    unawaited(_loadScores());
    // with a downloaded voice: make every kana of this page in that voice in the background, so taps start at once
    final vs = VoiceService.maybe;
    if (vs != null && vs.prefs.packVoice != null) {
      unawaited(vs.prefetch([
        for (final s in kanaSections)
          for (final row in s.rows)
            for (final k in row)
              if (k != null) kanaSound(_forScript(k)).speak,
      ]));
    }
  }

  Future<void> _loadScores() async {
    try {
      final u = await UserStore.open();
      _user = u;
      u.addListener(_reload);
      _reload();
    } catch (_) {
      /* scores are optional (e.g. in tests) */
    }
  }

  void _reload() {
    if (mounted && _user != null) setState(() => _scores = _user!.bestScores());
  }

  @override
  void dispose() {
    _user?.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sections = <(String, String, List<List<String?>>, int)>[
      for (final s in kanaSections) (s.titleFa, s.subtitleFa, s.rows, s.columns),
      if (widget.script == 'katakana') ('ترکیب‌های ویژهٔ کاتاکانا', 'برای صداهای واژه‌های خارجی', katakanaExtended, 5),
      (
        widget.script == 'katakana' ? 'ッ کوچک و ー' : 'っ کوچک',
        widget.script == 'katakana'
            ? 'ッ همخوانِ بعدی را دوبار می‌کند (مکث کوتاه)؛ ー صدادارِ قبلی را می‌کشد'
            : 'っ همخوانِ بعدی را دوبار می‌کند (مکث کوتاه)',
        [widget.script == 'katakana' ? kanaSpecialsKatakana : kanaSpecialsHiragana],
        5,
      ),
    ];
    var cell = 0;
    final learned = _scores.entries.where((e) => e.value >= 80).length;
    return ListView(
      padding: cnPagePadding(context, start: 14, end: 14),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: CN.card(glow: CN.primary),
          child: Row(
            children: [
              Text(
                widget.script == 'katakana' ? 'カ' : 'か',
                style: JaText.style(size: 46, weight: FontWeight.w700, color: CN.primary),
              ).animate(onPlay: (c) => loopFew(c, reverse: true)).rotate(begin: -0.02, end: 0.02, duration: 1800.ms, curve: Curves.easeInOut).isolated(),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('روی هر حرف بزنید تا تلفظش را بشنوید؛ نگه دارید تا ترتیب خطوط و تمرین باز شود.',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      'حرف‌هایی که با امتیاز ۸۰ یا بیشتر بنویسید طلایی می‌شوند. تا حالا: ${faDigits(learned)} حرف',
                      style: TextStyle(fontSize: 12, color: CN.textDim),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ).stagger(0),
        const SizedBox(height: 6),
        for (final (title, sub, rows, cols) in sections) ...[
          const SizedBox(height: 18),
          Text(
            title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: CN.primaryText),
          ),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 12, color: CN.textDim)),
          const SizedBox(height: 10),
          Directionality(
            textDirection: TextDirection.ltr, // gojūon columns read a-i-u-e-o left to right
            child: Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        for (var c = 0; c < cols; c++) ...[
                          if (c > 0) const SizedBox(width: 8),
                          Expanded(
                            child: c < row.length && row[c] != null
                                ? _KanaCell(
                                    kana: _forScript(row[c]!),
                                    score: _scores[_forScript(row[c]!)],
                                    index: cell++,
                                  )
                                : const SizedBox(height: 122),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

extension on _KanaGridState {
  String _forScript(String k) => k == 'ー' ? k : kanaForScript(k, widget.script);
}

class _KanaCell extends StatelessWidget {
  const _KanaCell({required this.kana, required this.index, this.score});
  final String kana;
  final int index;
  final int? score;

  @override
  Widget build(BuildContext context) {
    final mastered = (score ?? 0) >= 80;
    final cell = PressableCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          border: mastered ? CN.accent.withValues(alpha: 0.55) : null,
          glow: mastered ? CN.accent : null,
          // one tap = open the character for learning (no hold gestures, feedback 2026-12-26); sound only from the
          // explicit play control on the tile (no audio on opening or tapping a card)
          onTap: () => Navigator.of(context).push(cnRoute(CharacterDetailScreen(character: kana))),
          child: Column(
            key: Key('kana-tile-$kana'),
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 54,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Hero(
                        tag: 'glyph-$kana',
                        child: Material(
                          type: MaterialType.transparency,
                          child: Text(
                            kana,
                            style: JaText.style(
                              size: kana.length > 1 ? 22 : 28,
                              weight: FontWeight.w600,
                              color: mastered ? CN.accent : CN.text,
                            ).copyWith(height: 1.25),
                          ),
                        ),
                      ),
                      if (kanaSound(kana).clipId != null)
                        Text(
                          kanaSound(kana).persian,
                          textDirection: TextDirection.rtl,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: CN.accentText, height: 1.2),
                        ),
                    ],
                  ),
                ),
              ),
              // a full-width 48dp play strip (Android tap-target size); the rest of the tile opens the character
              Semantics(
                button: true,
                label: 'شنیدن تلفظ $kana',
                child: InkResponse(
                  key: Key('kana-tile-play-$kana'),
                  containedInkWell: true,
                  highlightShape: BoxShape.rectangle,
                  onTap: () {
                    final s = kanaSound(kana);
                    playJapanese(context, s.speak, clipId: s.clipId, key: 'academy:${s.speak}');
                  },
                  child: SizedBox(
                    height: 52, // ≥ 48dp even where a row of cells is scaled down to fit
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.volume_up_rounded, size: 16, color: CN.audio),
                          const SizedBox(width: 2),
                          Text(
                            kanaSound(kana).romaji,
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: CN.textDim, height: 1.1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    // entrance only for the first screenful (tiles scrolled into view appear at once)
    return index < 60
        ? cell.animate(delay: (18 * index).ms).fadeIn(duration: 260.ms).scaleXY(begin: 0.7, end: 1, duration: 380.ms, curve: Curves.easeOutBack)
        : cell;
  }
}

// =============================================================================================
// Kanji

class _KanjiBrowser extends StatefulWidget {
  const _KanjiBrowser({required this.db, required this.user});
  final DictDb db;
  final UserStore user;
  @override
  State<_KanjiBrowser> createState() => _KanjiBrowserState();
}

class _KanjiBrowserState extends State<_KanjiBrowser> {
  int _level = 5;
  final _q = TextEditingController();
  Timer? _debounce;
  List<KanjiInfo> _items = const [];
  Map<String, int> _scores = const {};

  @override
  void initState() {
    super.initState();
    _load();
    widget.user.addListener(_scoresChanged);
    _scores = widget.user.bestScores();
  }

  void _scoresChanged() {
    if (mounted) setState(() => _scores = widget.user.bestScores());
  }

  @override
  void dispose() {
    widget.user.removeListener(_scoresChanged);
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _load() {
    final q = _q.text.trim();
    setState(() => _items = q.isEmpty ? widget.db.kanjiByJlpt(_level, limit: _level == 0 ? 1500 : 4000) : widget.db.searchKanji(q));
  }

  @override
  Widget build(BuildContext context) {
    const levels = [(5, 'N5'), (4, 'N4'), (3, 'N3'), (2, 'N2'), (1, 'N1'), (0, 'دیگر')];
    final searching = _q.text.trim().isNotEmpty;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: TextField(
              controller: _q,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'کانجی، خوانش (やま / yama) یا معنی فارسی/انگلیسی',
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 250), _load);
              },
            ),
          ),
        ),
        if (!searching)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final (lv, label) in levels)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        selected: _level == lv,
                        selectedColor: CN.primary,
                        backgroundColor: CN.surface,
                        onSelected: (_) {
                          _level = lv;
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Column(
                key: ValueKey('lvl-$_level-$searching-${_items.length}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kanjiLevelTitle(searching ? null : _level, _items.length),
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  if (!searching) ...[
                    const SizedBox(height: 2),
                    Text(kanjiLevelSubtitle(_level, _items.length), style: TextStyle(fontSize: 12, color: CN.textDim)),
                  ],
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: cnPagePadding(context, start: 14, top: 0, end: 14),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 96,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.6, // glyph + meaning on top, a 48dp play strip below
            ),
            itemCount: _items.length,
            itemBuilder: (context, i) {
              final k = _items[i];
              final mastered = (_scores[k.literal] ?? 0) >= 80;
              final say = kanjiSpeakText(k.kunyomi, k.onyomi);
              final tile = Stack(
                children: [
                  Positioned.fill(
                    child: PressableCard(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 52),
                border: mastered ? CN.accent.withValues(alpha: 0.55) : null,
                onTap: () => Navigator.of(context).push(cnRoute(CharacterDetailScreen(character: k.literal))),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Hero(
                        tag: 'glyph-${k.literal}',
                        child: Material(
                          type: MaterialType.transparency,
                          child: Text(
                            k.literal,
                            style: JaText.style(size: 32, weight: FontWeight.w600, color: mastered ? CN.accent : CN.text),
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: k.meaningsFa.isNotEmpty ? TextDirection.rtl : TextDirection.ltr,
                        child: Text(
                          switch (k.mainMeaning) {
                            null => '',
                            final m when m.length > 12 => '${m.substring(0, 11)}…',
                            final m => m,
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: CN.textDim),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Semantics(
                      button: true,
                      label: 'شنیدن تلفظ ${k.literal}',
                      child: InkResponse(
                        key: Key('kanji-play-${k.literal}'),
                        radius: 24,
                        onTap: () => playJapanese(context, say ?? ''),
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: (say == null ? CN.textDim : CN.audio).withValues(alpha: 0.16)),
                              child: Icon(say == null ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 18, color: say == null ? CN.textDim : CN.audio),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
              // entrance only for the first screenful: tiles scrolled into view appear at once (an animation on every
              // tile that scrolls in made flings stutter and tiles pop in late)
              return i < 40 ? tile.animate(delay: (12 * i).ms).fadeIn(duration: 240.ms).scaleXY(begin: 0.85, end: 1, curve: Curves.easeOutBack) : tile;
            },
          ),
        ),
      ],
    );
  }
}

/// Wraps Latin text (N5, JLPT) in a left-to-right isolate so it never swaps places with Persian
/// digits around it in a right-to-left line.
String ltr(String s) => '\u2066$s\u2069';

/// Plain-Persian heading of the kanji list. [level] null = search results.
String kanjiLevelTitle(int? level, int count) => switch (level) {
  null => '${faDigits(count)} نتیجه',
  0 => 'کانجی‌های پرکاربرد دیگر',
  5 => 'کانجی‌های سطح ${ltr('N5')} (ساده‌ترین)',
  1 => 'کانجی‌های سطح ${ltr('N1')} (سخت‌ترین)',
  final l => 'کانجی‌های سطح ${ltr('N$l')}',
};

String kanjiLevelSubtitle(int level, int count) => level == 0
    ? '${faDigits(count)} کانجی رایج که در سطح‌بندی آزمون ${ltr('JLPT')} نیامده‌اند (مثلاً در اسم‌ها و روزنامه‌ها)'
    : '${faDigits(count)} کانجی، بر پایهٔ سطح‌بندی آزمون ${ltr('JLPT')} (فهرست غیررسمی جاناتان والر)';
