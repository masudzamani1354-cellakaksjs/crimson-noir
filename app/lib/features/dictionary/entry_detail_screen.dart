import 'package:flutter/material.dart';

import '../assistant/assistant_logic.dart' show AssistantContext;
import '../assistant/assistant_screen.dart' show AskAiButton;
import 'package:flutter_animate/flutter_animate.dart';

import '../../audio/widgets/voice_picker.dart';
import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/connectivity/connectivity_service.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/kana_hepburn.dart';
import '../academy/character_detail_screen.dart';
import 'dict_db.dart';
import 'dict_widgets.dart';
import '../../audio/widgets/fa_speak.dart';
import 'user_store.dart';
import '../study/dna_sheet.dart' show DnaButton;
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

class EntryDetailScreen extends StatelessWidget {
  const EntryDetailScreen({super.key, required this.entryId});
  final int entryId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('جزئیات واژه', '単語のくわしい内容')), actions: const [VoiceMenuButton()]),
      body: DictGate(
        builder: (context, db, user) {
          final e = db.entry(entryId);
          if (e == null) return EmptyState(icon: Icons.help_outline, title: tr('این واژه در واژه‌نامه نیست', 'この単語は辞書にありません'));
          return _EntryBody(entry: e, db: db, user: user);
        },
      ),
    );
  }
}

class _EntryBody extends StatefulWidget {
  const _EntryBody({required this.entry, required this.db, required this.user});
  final DictEntry entry;
  final DictDb db;
  final UserStore user;
  @override
  State<_EntryBody> createState() => _EntryBodyState();
}

class _EntryBodyState extends State<_EntryBody> {
  Map<String, dynamic>? _fa;
  bool _loadingFa = false;
  String? _faError; // short Persian notice; the offline content stays usable

  DictEntry get e => widget.entry;

  @override
  void initState() {
    super.initState();
    _fa = widget.user.cachedPersian(e.id);
    widget.user.addListener(_refresh);
    // A word without the offline Persian glosses gets the AI Persian meaning automatically, once, when the server is
    // reachable (cached in the user store, so the list shows it next time); offline nothing is waited on. Words that
    // already have the offline Persian do not spend the server's quota unless the user asks for the AI explanation.
    if (_fa == null && !e.hasOfflineFa && AppServices.isReady && AppServices.I.connectivity.level == NetLevel.online) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetchPersian());
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.user.removeListener(_refresh);
    super.dispose();
  }

  bool get _faExplainedForThisSide => (_fa?['explain_lang'] == 'ja') == isJaSide;

  Future<void> _fetchPersian() async {
    if (!AppServices.isReady || _loadingFa) return;
    setState(() {
      _loadingFa = true;
      _faError = null;
    });
    try {
      final j = await AppServices.I.api
          .explainWord(e.headword, reading: e.reading, entry: e.toExplainJson())
          .timeout(const Duration(seconds: 45));
      widget.user.cachePersian(e.id, j);
      if (mounted) setState(() => _fa = j);
    } catch (err) {
      final offline = err is ApiException && err.kind == ApiErrorKind.offline;
      if (mounted) {
        setState(
          () => _faError = offline
              ? tr('آفلاین هستید؛ معنی فارسی هوش مصنوعی بعداً با اینترنت گرفته می‌شود.', 'オフラインです。ペルシア語の意味（AI）はインターネットにつながってから取ります。')
              : tr('معنی فارسی هوش مصنوعی گرفته نشد (اتصال یا سرور).', 'ペルシア語の意味（AI）を取れませんでした（接続かサーバー）。'),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingFa = false);
    }
  }

  List<Map<String, dynamic>> get _faSenses =>
      ((_fa?['senses'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();

  Map<String, dynamic>? _faFor(int senseOrd) {
    for (final s in _faSenses) {
      if (s['sense_index'] == senseOrd) return s;
    }
    return null;
  }

  String? _faExample(String ja) {
    for (final x in ((_fa?['examples'] as List?) ?? const []).whereType<Map>()) {
      if ((x['ja'] as String?)?.trim() == ja.trim()) return x['fa'] as String?;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.db.tagDescriptions;
    final fav = widget.user.isFavorite(e.id);
    final allMisc = {for (final s in e.senses) ...s.misc};
    final kanjiChars = e.headword.runes.where(isKanji).map(String.fromCharCode).toSet().toList();
    final xrefs = {for (final s in e.senses) ...s.xref}.toList();
    final ants = {for (final s in e.senses) ...s.ant}.toList();
    final compounds = e.kanjiForms.isNotEmpty ? widget.db.compoundsOf(e.headword) : <EntrySummary>[];
    var i = 0;

    return ListView(
      padding: cnPagePadding(context),
      children: [
        // ---------------------------------------------------------------- header
        Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
          decoration: CN.card(glow: CN.primary, radius: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SelectableText(
                            e.headword,
                            style: JaText.style(size: 40, weight: FontWeight.w700),
                          ).animate().fadeIn(duration: 400.ms).scaleXY(begin: 0.9, end: 1, curve: Curves.easeOutBack, duration: 520.ms),
                          if (e.kanjiForms.isNotEmpty) SelectableText(e.reading, style: JaText.style(size: 18, color: CN.textDim)),
                          if (e.romaji != null)
                            SelectableText(
                              e.romaji!,
                              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: CN.text, letterSpacing: 0.6),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Column(
                    children: [
                      FavoriteButton(
                        on: fav,
                        onChanged: (v) {
                          Haptics.medium();
                          widget.user.setFavorite(e.id, v);
                          showCnSnack(context, v ? tr('به واژه‌های من اضافه شد', 'わたしの単語に追加しました') : tr('از واژه‌های من حذف شد', 'わたしの単語から外しました'));
                        },
                      ),
                      IconButton(
                        tooltip: tr('افزودن به مجموعه', '単語帳に追加'),
                        icon: Icon(Icons.playlist_add_rounded, color: CN.textDim),
                        onPressed: () => showCollectionsSheet(context, widget.user, e.id),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (e.common) TagChip(tr('رایج', 'よく使う'), color: CN.accent, icon: Icons.star_rounded),
                  if (e.jlpt != null) TagChip(jlptLabel(e.jlpt!), color: CN.primary),
                  for (final m in allMisc) MiscChip(m, en: tags[m]),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  CopyButton(text: e.headword, label: tr('واژه', '単語'), compact: true),
                  if (e.romaji != null) CopyButton(text: e.romaji!, label: tr('روماجی', 'ローマ字'), compact: true),
                ],
              ),
            ],
          ),
        ).stagger(i++),
        const SizedBox(height: 14),

        // ---------------------------------------------------------------- Persian (AI)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: CN.card(border: CN.accent.withValues(alpha: 0.3)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: CN.accent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tr('معنی فارسی', 'ペルシア語の意味'), style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  if (_fa != null)
                    IconButton(
                      tooltip: tr('دریافت دوباره', '取り直す'),
                      icon: Icon(Icons.refresh_rounded, size: 20, color: CN.textDim),
                      onPressed: _loadingFa ? null : _fetchPersian,
                    ),
                ],
              ),
              Text(tr('ترجمه هوش مصنوعی از JMdict', 'JMdict からのAI訳'), style: TextStyle(fontSize: 11.5, color: CN.accent.withValues(alpha: 0.85))),
              const SizedBox(height: 10),
              if (_loadingFa) const SkeletonCard(lines: 3, title: false),
              if (!_loadingFa && _fa != null) ...[
                // The summary and warnings are written in the explanation language the answer says (explain_lang "ja" on the
                // Japanese side); an answer cached on the other side keeps only its Persian meanings here.
                if (_faExplainedForThisSide && ((_fa!['summary_fa'] as String?)?.isNotEmpty ?? false))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Text(_fa!['summary_fa'] as String, style: const TextStyle(fontSize: 15, height: 1.7))),
                      if (_fa!['explain_lang'] != 'ja') FaSpeakButton(_fa!['summary_fa'] as String),
                    ]),
                  ),
                for (final s in _faSenses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${faDigits((s['sense_index'] as int? ?? 0) + 1)}. ',
                          style: TextStyle(color: CN.primaryText, fontWeight: FontWeight.w800),
                        ),
                        Expanded(
                          child: Text(
                            ((s['meanings_fa'] as List?) ?? const []).join(tr('، ', '、')),
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_faExplainedForThisSide)
                for (final w in ((_fa!['warnings_fa'] as List?) ?? const []))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: WarnNote(text: '$w'),
                  ),
              ],
              if (!_loadingFa && _fa == null && _faError != null)
                Row(
                  key: const Key('entry-net-note'),
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 16, color: CN.textDim),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_faError!, style: TextStyle(fontSize: 12, color: CN.textDim))),
                    TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: _fetchPersian,
                      child: Text(tr('تلاش دوباره', 'もう一度')),
                    ),
                  ],
                ),
              if (!_loadingFa && _fa == null && _faError == null && e.hasOfflineFa)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RubyLabel(
                    tr('معنی فارسی هر کاربرد در بخش «معانی» پایین آمده (ترجمه‌ی ماشینی، بدون اینترنت). برای خلاصه، یادداشت کاربرد و ترجمه‌ی نمونه‌جمله‌ها:', '使い方ごとのペルシア語の意味は、下の「意味」にあります（機械翻訳《きかいほんやく》・インターネットなし）。まとめ・使い方のメモ・例文の訳はこちら：'),
                    style: TextStyle(fontSize: 12.5, color: CN.textDim, height: 1.6),
                  ),
                ),
              if (!_loadingFa && _fa == null && _faError == null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: AppServices.isReady ? _fetchPersian : null,
                    icon: const Icon(Icons.translate_rounded, size: 18),
                    label: Text(e.hasOfflineFa ? tr('توضیح فارسی هوش مصنوعی', 'ペルシア語の説明（AI）') : tr('دریافت معنی فارسی', 'ペルシア語の意味を取る')),
                  ),
                ),
            ],
          ),
        ).stagger(i++),
        const SizedBox(height: 14),

        // ---------------------------------------------------------------- senses (JMdict)
        CollapsibleSection(
          title: e.senses.any((s) => s.glossFa != null) || _faSenses.isNotEmpty ? tr('معانی (فارسی، با انگلیسی JMdict)', '意味（ペルシア語・JMdict の英語つき）') : tr('معانی (JMdict، انگلیسی)', '意味（JMdict・英語）'),
          letter: e.senses.any((s) => s.glossFa != null) || _faSenses.isNotEmpty ? tr('فا', 'ペ') : 'EN',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final s in e.senses) _SenseView(sense: s, tags: tags, fa: _faFor(s.ord), db: widget.db)],
          ),
        ).stagger(i++),
        const SizedBox(height: 10),
        // «از هوش مصنوعی بپرس» / 「AIに聞く」: opens the side's AI screen with this word preloaded
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AskAiButton(
            item: AssistantContext(
              kind: 'dictionary',
              title: e.headword == e.reading ? e.headword : '${e.headword}（${e.reading}）',
              text: [
                for (final s in e.senses.take(4)) [if (s.glossFa != null) s.glossFa!, s.glosses.take(4).join('; ')].join(' / '),
              ].join('\n'),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ---------------------------------------------------------------- forms
        if (e.kanjiForms.length + e.kanaForms.length > 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CollapsibleSection(
              title: tr('شکل‌های نوشتاری و خوانش‌ها', '書き方と読み'),
              initiallyExpanded: false,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in [...e.kanjiForms, ...e.kanaForms])
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: CN.bg.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(f.text, style: JaText.style(size: 17, weight: FontWeight.w600)),
                          if (f.romaji != null) Text(f.romaji!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          for (final inf in f.info)
                            Text(
                              formInfoFa[inf] != null ? loc(formInfoFa[inf]!) : (tags[inf] ?? inf),
                              style: TextStyle(fontSize: 11, color: CN.accent.withValues(alpha: 0.9)),
                            ),
                          if (f.common) Text(tr('رایج', 'よく使う'), style: TextStyle(fontSize: 11, color: CN.accent.withValues(alpha: 0.9))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ).stagger(i++),

        // ---------------------------------------------------------------- synonyms / antonyms
        if (xrefs.isNotEmpty || ants.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CollapsibleSection(
              title: tr('هم‌معنی / مرتبط و متضاد', '同じ意味・関係のある言葉と反対の言葉'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (xrefs.isNotEmpty) ...[
                    Text(tr('مرتبط یا هم‌معنی (ارجاع JMdict)', '関係のある言葉・同じ意味の言葉（JMdict の参照）'), style: TextStyle(fontSize: 12, color: CN.textDim)),
                    const SizedBox(height: 6),
                    _RefChips(refs: xrefs, db: widget.db, color: CN.text),
                  ],
                  if (ants.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(tr('متضاد', '反対の言葉'), style: TextStyle(fontSize: 12, color: CN.textDim)),
                    const SizedBox(height: 6),
                    _RefChips(refs: ants, db: widget.db, color: CN.primary),
                  ],
                ],
              ),
            ),
          ).stagger(i++),

        // ---------------------------------------------------------------- examples
        if (e.examples.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CollapsibleSection(
              title: tr('نمونه‌جمله‌ها (Tatoeba)', '例文（Tatoeba）'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final x in e.examples.take(8))
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: CN.bg.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: JaWithRomaji(x.ja, jaSize: 17, romajiSize: 13.5)),
                            DnaButton(x.ja, key: Key('dict-ex-dna-${x.ja.hashCode}'), size: 32),
                          ]),
                          if (_faExample(x.ja) != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Expanded(child: Text(_faExample(x.ja)!, style: const TextStyle(fontSize: 14.5))),
                                FaSpeakButton(_faExample(x.ja)!, size: 26),
                                DnaButton(_faExample(x.ja)!, size: 28),
                              ]),
                            ),
                          if (x.en != null)
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(x.en!, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ).stagger(i++),

        // ---------------------------------------------------------------- kanji in the word
        if (kanjiChars.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CollapsibleSection(
              title: tr('کانجی‌های این واژه', 'この単語の漢字'),
              accent: CN.accent,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final k in kanjiChars)
                    _KanjiChip(
                      ch: k,
                      info: widget.db.kanji(k),
                      onTap: () => Navigator.of(context).push(cnRoute(CharacterDetailScreen(character: k))),
                    ),
                ],
              ),
            ),
          ).stagger(i++),

        // ---------------------------------------------------------------- compounds
        if (compounds.isNotEmpty)
          CollapsibleSection(
            title: tr('ترکیب‌ها و عبارت‌های رایج', 'よく使う組み合わせと言い方'),
            initiallyExpanded: false,
            child: Column(
              children: [
                for (var j = 0; j < compounds.length; j++)
                  EntryTile(
                    entry: compounds[j],
                    index: j,
                    persian: widget.user.persianGloss(compounds[j].id),
                    onTap: () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: compounds[j].id))),
                  ),
              ],
            ),
          ).stagger(i++),
        const SizedBox(height: 12),
        Text(
          tr('منبع: JMdict (EDRDG, CC BY-SA 4.0) · شناسه ${e.id}', '出典：JMdict（EDRDG, CC BY-SA 4.0）・ID ${e.id}'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: CN.textFaint),
        ),
      ],
    );
  }
}

class _SenseView extends StatelessWidget {
  const _SenseView({required this.sense, required this.tags, required this.db, this.fa});
  final DictSense sense;
  final Map<String, String> tags;
  final Map<String, dynamic>? fa;
  final DictDb db;

  @override
  Widget build(BuildContext context) {
    final s = sense;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Text(
              faDigits(s.ord + 1),
              style: TextStyle(color: CN.primaryText, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final p in s.pos) TagChip(posLabel(p, tags), color: CN.textDim),
                    for (final m in s.misc) MiscChip(m, en: tags[m]),
                    for (final f in s.field) TagChip(tags[f] ?? f, color: CN.textDim),
                    for (final d in s.dial) TagChip(tr('گویش: ${tags[d] ?? d}', '方言：${tags[d] ?? d}'), color: CN.accent),
                  ],
                ),
                const SizedBox(height: 4),
                // Persian first (offline machine translation, else the cached AI meaning), English beside / under it.
                Builder(
                  builder: (context) {
                    final ai = (fa?['meanings_fa'] as List?)?.whereType<String>().toList() ?? const <String>[];
                    final faLine = s.glossFa ?? (ai.isEmpty ? null : ai.join(tr('، ', '、')));
                    return FaEnGloss(
                      key: Key('sense-${s.ord}'),
                      fa: faLine,
                      en: s.glosses.join('; '),
                      faSize: 15.5,
                      enSize: 14,
                      selectable: true,
                      faTrailing: faLine == null ? null : FaSpeakButton(faLine, size: 26),
                    );
                  },
                ),
                if (fa?['usage_note_fa'] is String && (fa!['usage_note_fa'] as String).isNotEmpty)
                  Text(fa!['usage_note_fa'] as String, style: TextStyle(fontSize: 12.5, color: CN.accentText)),
                if (s.info != null)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: SizedBox(
                      width: double.infinity,
                      child: Text(
                        s.info!,
                        style: TextStyle(fontSize: 12, color: CN.textDim, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ),
                if (s.lsource.isNotEmpty)
                  Text(
                    tr('ریشهٔ وام‌واژه: ${s.lsource.map((l) => l.replaceFirst(':', ' · ')).join('، ')}', '外来語のもと：${s.lsource.map((l) => l.replaceFirst(':', '・')).join('、')}'),
                    style: TextStyle(fontSize: 12, color: CN.textDim),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RefChips extends StatelessWidget {
  const _RefChips({required this.refs, required this.db, required this.color});
  final List<String> refs;
  final DictDb db;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final r in refs)
          Builder(
            builder: (context) {
              final id = db.resolveXref(r);
              final label = r.split('・').where((p) => int.tryParse(p) == null).join('・');
              return ActionChip(
                backgroundColor: CN.bg.withValues(alpha: 0.5),
                side: BorderSide(color: color.withValues(alpha: 0.35)),
                label: Text(label, style: JaText.style(size: 15, color: color)),
                onPressed: id == null ? null : () => Navigator.of(context).push(cnRoute(EntryDetailScreen(entryId: id))),
              );
            },
          ),
      ],
    );
  }
}

class _KanjiChip extends StatelessWidget {
  const _KanjiChip({required this.ch, required this.info, required this.onTap});
  final String ch;
  final KanjiInfo? info;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return PressableCard(
      onTap: onTap,
      padding: const EdgeInsets.all(10),
      child: SizedBox(
        width: 120,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ch,
              style: JaText.style(size: 34, weight: FontWeight.w700, color: CN.accent),
            ),
            if (info != null && info!.meaningsFa.isNotEmpty)
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  kanjiMeaningsPreview(info!.meaningsFa, 2, tr('، ', '、')),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: CN.text),
                ),
              ),
            if (info != null)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  kanjiMeaningsPreview(info!.meanings, 2, ', '),
                  textAlign: TextAlign.center,
                  maxLines: info!.meaningsFa.isEmpty ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: info!.meaningsFa.isEmpty ? 11.5 : 10.5, color: CN.textDim),
                ),
              ),
            const SizedBox(height: 2),
            Text(tr('تمرین نوشتن ←', '書く練習 →'), style: TextStyle(fontSize: 11, color: CN.primaryText)),
          ],
        ),
      ),
    );
  }
}
