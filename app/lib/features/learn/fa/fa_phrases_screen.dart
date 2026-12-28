// Japanese-speaker side (Japanese UI, learns Persian) — twins of the Persian side's 旅行フレーズ and 会話劇:
//   FaPhrasebookScreen — Persian travel phrases for a Japanese traveller in Iran, by scene (Tehrani spoken Persian,
//                        Latin reading, Japanese meaning, Persian audio, notes on taarof and customs)
//   FaDialoguesScreen  — short Persian dialogues; each speaker's lines are read with a voice of that speaker's
//                        gender on the user's chosen Persian engine (Edge Dilara/Farid, an installed Piper voice)
// Data: assets/content/fa_phrases.json (tools/academy/src/fa_phrases.py, fa_dialogues.py; Japanese readings
// checked against JmdictFurigana, Latin readings checked against the spelling by tools/academy/finglish_check.py).
// Audio is made when a line is played (no bundled Persian clips): Edge online, Piper offline once downloaded.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';

import '../../../audio/voice_service.dart';
import '../../../audio/widgets/speak.dart';
import '../../../core/mode/app_side.dart' show rubyBase;
import '../../../core/widgets/bidi_text.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../../core/widgets/ruby_label.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import 'fa_course_screen.dart' show faStyle, jaPage;

Future<Map<String, dynamic>> _pack() => LearnPacks.load('fa_phrases');

const _intro = 'テヘランでふつうに話《はな》すペルシア語《ご》（話し言葉《ことば》）です。文《ぶん》はこのアプリが書《か》いたもので、言葉と読《よ》み方《かた》は下《した》の資料《しりょう》で確《たし》かめました。▶で音声《おんせい》（ネット：Edge、ダウンロード後《ご》：Piper）。';

/// One Persian line: Persian (RTL), Latin reading, Japanese meaning, play button; an optional note below.
class FaPhraseTile extends StatelessWidget {
  const FaPhraseTile({super.key, required this.item, this.spec});
  final Map<String, dynamic> item;
  final FaSpec? spec;
  @override
  Widget build(BuildContext context) {
    final fa = item['fa'] as String;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Directionality(textDirection: TextDirection.rtl, child: Text(fa, style: faStyle(21))),
              RomanText(item['latin'] as String, key: const Key('fa-latin'), style: TextStyle(fontSize: 13.5, color: CN.accentText, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              RubyLabel(item['ja'] as String, style: JaText.style(size: 14.5).copyWith(height: 1.5)),
            ]),
          ),
          SpeakButton(size: 40, tooltip: '再生', request: () => SpeakRequest(fa, lang: 'fa', key: 'fa:${spec?.gender ?? ''}:$fa', fa: spec)),
        ]),
        if (item['note'] != null) ...[const SizedBox(height: 6), GoldNote(text: item['note'] as String)],
      ]),
    );
  }
}

// ───────────────────────────── Phrasebook ─────────────────────────────

class FaPhrasebookScreen extends StatelessWidget {
  const FaPhrasebookScreen({super.key});
  @override
  // The page (app bar + Scaffold) is there from the first frame; the scene tabs come with the pack.
  Widget build(BuildContext context) => jaPage(
        title: 'ペルシア語の旅行フレーズ',
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: _pack,
          builder: (context, pack) {
            final scenes = maps(pack['scenes']);
            return DefaultTabController(
              length: scenes.length,
              child: Column(children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    indicatorColor: CN.primary,
                    labelColor: CN.accentText,
                    unselectedLabelColor: CN.textDim,
                    tabs: [
                      for (final s in scenes) Tab(key: Key('faphr-tab-${s['id']}'), text: '${s['icon']} ${rubyBase(s['title'] as String)}'),
                    ],
                  ),
                ),
                Expanded(child: TabBarView(children: [for (final s in scenes) _SceneList(scene: s, sources: maps(pack['sources']))])),
              ]),
            );
          },
        ),
      );
}

class _SceneList extends StatelessWidget {
  const _SceneList({required this.scene, required this.sources});
  final Map<String, dynamic> scene;
  final List<Map<String, dynamic>> sources;
  @override
  Widget build(BuildContext context) {
    final items = maps(scene['items']);
    return ListView.builder(
      key: PageStorageKey('faphr-${scene['id']}'),
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: RubyLabel(_intro, style: JaText.style(size: 12.5, color: CN.textDim).copyWith(height: 1.5))),
              const SizedBox(width: 8),
              TagChip('${items.length}', icon: Icons.chat_bubble_outline_rounded),
            ]),
          );
        }
        if (i == items.length + 1) return SourcesCard(sources: sources, ja: true);
        final it = items[i - 1];
        return FaPhraseTile(key: Key('faphr-${it['id']}'), item: it).stagger((i - 1) % 12);
      },
    );
  }
}

// ───────────────────────────── Dialogues ─────────────────────────────

class FaDialoguesScreen extends StatelessWidget {
  const FaDialoguesScreen({super.key});
  @override
  Widget build(BuildContext context) => jaPage(
        title: 'ペルシア語の会話',
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: _pack,
          builder: (context, pack) {
            final ds = maps(pack['dialogues']);
            return ListView.builder(
              padding: cnPagePadding(context, top: 10),
              itemCount: ds.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: RubyLabel('イランでよくある場面《ばめん》の短《みじか》い会話《かいわ》です。女性《じょせい》のせりふは女性の声、男性《だんせい》のせりふは男性の声で読《よ》みます（えらんだエンジンにその声があるとき）。', style: JaText.style(size: 12.5, color: CN.textDim).copyWith(height: 1.5)),
                  );
                }
                if (i == ds.length + 1) return SourcesCard(sources: maps(pack['sources']), ja: true);
                final d = ds[i - 1];
                final cast = (d['cast'] as Map).cast<String, dynamic>();
                return PressableCard(
                  key: Key('fadlg-${d['id']}'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FaDialogueScreen(dialogue: d, sources: maps(pack['sources'])))),
                  child: Row(children: [
                    Text(d['icon'] as String, style: const TextStyle(fontSize: 28)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        RubyLabel(d['title'] as String, style: JaText.style(size: 16, weight: FontWeight.w800).copyWith(height: 1.5)),
                        RubyLabel(
                          '${[for (final c in cast.values) (c as Map)['role'] as String].join('・')}　${(d['lines'] as List).length}行《ぎょう》',
                          style: JaText.style(size: 12.5, color: CN.textDim).copyWith(height: 1.5),
                        ),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: CN.textDim),
                  ]),
                ).stagger((i - 1) % 12);
              },
            );
          },
        ),
      );
}

class FaDialogueScreen extends StatefulWidget {
  const FaDialogueScreen({super.key, required this.dialogue, this.sources = const []});
  final Map<String, dynamic> dialogue;
  final List<Map<String, dynamic>> sources;
  @override
  State<FaDialogueScreen> createState() => _FaDialogueScreenState();
}

class _FaDialogueScreenState extends State<FaDialogueScreen> {
  bool _playingAll = false;
  int _current = -1;
  int _run = 0;
  bool _showLatin = true;

  List<Map<String, dynamic>> get _lines => maps(widget.dialogue['lines']);
  Map<String, dynamic> get _cast => (widget.dialogue['cast'] as Map).cast<String, dynamic>();
  String _gender(String who) => ((_cast[who] as Map?)?['gender'] as String?) ?? 'f';
  SpeakRequest _req(Map<String, dynamic> l) {
    final g = _gender(l['who'] as String);
    return SpeakRequest(l['fa'] as String, lang: 'fa', key: 'fa:$g:${l['fa']}', fa: FaSpec.speaker(g));
  }

  Future<void> _playAll() async {
    final vs = VoiceService.maybe;
    if (vs == null) return;
    final run = ++_run;
    setState(() => _playingAll = true);
    for (var i = 0; i < _lines.length; i++) {
      if (!mounted || run != _run) return;
      final l = _lines[i];
      final r = _req(l);
      setState(() => _current = i);
      final done = Completer<void>();
      void listener() {
        final pb = vs.state.value;
        if (pb.key == r.key && !pb.playing && !pb.loading && !done.isCompleted) done.complete();
        if (pb.key != r.key && !done.isCompleted) done.complete();
      }

      await vs.speak(r);
      vs.state.addListener(listener);
      await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
      vs.state.removeListener(listener);
      if (vs.state.value.error != null) break; // a failed line is reported by its button; nothing else plays instead
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (mounted && run == _run) setState(() => _playingAll = false);
  }

  void _stop() {
    _run++;
    VoiceService.maybe?.stop();
    setState(() => _playingAll = false);
  }

  @override
  void dispose() {
    _run++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dialogue;
    final first = _cast.keys.first;
    return jaPage(
      title: rubyBase(d['title'] as String),
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in _cast.entries)
            Chip(
              avatar: Icon(((e.value as Map)['gender'] == 'f') ? Icons.face_3_rounded : Icons.face_rounded, size: 18, color: e.key == first ? CN.accent : CN.primary),
              label: RubyLabel((e.value as Map)['role'] as String, style: JaText.style(size: 13)),
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          FilledButton.icon(
            key: const Key('fadlg-playall'),
            onPressed: VoiceService.maybe == null ? null : (_playingAll ? _stop : _playAll),
            icon: Icon(_playingAll ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(_playingAll ? 'とめる' : 'ぜんぶ聞く', style: JaText.style(size: 14, weight: FontWeight.w700, color: VoiceService.maybe == null ? CN.textDim : CN.onPrimary)),
          ),
          const Spacer(),
          FilterChip(
            key: const Key('fadlg-latin'),
            label: Text('ローマ字', style: JaText.style(size: 13)),
            selected: _showLatin,
            onSelected: (v) => setState(() => _showLatin = v),
          ),
        ]),
        const SizedBox(height: 10),
        for (final (i, l) in _lines.indexed) _bubble(l, i, l['who'] == first),
        if (d['note'] != null) ...[const SizedBox(height: 6), GoldNote(text: d['note'] as String)],
        if (widget.sources.isNotEmpty) ...[const SizedBox(height: 10), SourcesCard(sources: widget.sources, ja: true)],
      ]),
    );
  }

  Widget _bubble(Map<String, dynamic> l, int i, bool mine) {
    final role = (_cast[l['who']] as Map)['role'] as String;
    final on = i == _current && _playingAll;
    return Align(
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          key: Key('fadlg-line-$i'),
          margin: EdgeInsets.only(bottom: 10, left: mine ? 0 : 36, right: mine ? 36 : 0),
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: BoxDecoration(
            color: (mine ? CN.accent : CN.primary).withValues(alpha: on ? 0.2 : 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: (mine ? CN.accent : CN.primary).withValues(alpha: on ? 0.8 : 0.3)),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                RubyLabel(role, style: JaText.style(size: 11.5, weight: FontWeight.w700, color: mine ? CN.accentText : CN.primaryText)),
                Directionality(textDirection: TextDirection.rtl, child: Text(l['fa'] as String, style: faStyle(19))),
                if (_showLatin) RomanText(l['latin'] as String, style: TextStyle(fontSize: 13, color: CN.accentText, fontWeight: FontWeight.w700)),
                RubyLabel(l['ja'] as String, style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
              ]),
            ),
            SpeakButton(size: 36, tooltip: '再生', request: () => _req(l)),
          ]),
        ),
      ),
    );
  }
}
