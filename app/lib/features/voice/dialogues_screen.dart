// Multi-character dialogues and stories (all ages and genders) plus a «تخیلی» fantasy category voiced with the
// on-device effects. Every line is pre-voiced (offline) and highlights word by word while it plays.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/media_controls.dart';
import '../../audio/voice_catalog.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import 'content.dart';
import '../readings/mecari/mecari_widgets.dart';
import '../study/dna_sheet.dart' show DnaButton;

const _catFa = {
  'daily': 'روزمره',
  'family': 'خانواده',
  'school': 'مدرسه',
  'work': 'کار',
  'conflict': 'دعوا و بحث',
  'health': 'سلامت',
  'help': 'کمک',
  'travel': 'سفر',
  'nightlife': 'شب‌گردی',
  'romance': 'عاشقانه',
  'food': 'غذا',
  'story': 'داستان',
  'fantasy': 'تخیلی',
};

class DialoguesScreen extends StatelessWidget {
  const DialoguesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('دیالوگ‌ها و داستان‌ها'), actions: const [VoiceMenuButton()]),
      body: FutureBuilder<Map<String, dynamic>>(
        future: ContentStore.load('dialogues'),
        builder: (context, snap) {
          final ds = (snap.data?['dialogues'] as List?)?.cast<Map>() ?? const [];
          if (ds.isEmpty) return const Center(child: CNLoader(size: 22));
          final cats = <String, List<Map>>{};
          for (final d in ds) {
            cats.putIfAbsent(d['cat'] as String, () => []).add(d);
          }
          var i = 0;
          return ListView(
            padding: cnPagePadding(context, top: 8),
            children: [
              for (final c in cats.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                  child: Text(_catFa[c.key] ?? c.key, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: c.key == 'fantasy' ? CN.accent : CN.text)),
                ),
                for (final d in c.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PressableCard(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DialoguePlayerScreen(dialogue: d.cast<String, dynamic>()))),
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        Text(d['icon'] as String, style: const TextStyle(fontSize: 30)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(d['title_fa'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                            Text(d['cast_fa'] as String, style: TextStyle(fontSize: 12, color: CN.text.withValues(alpha: 0.6))),
                          ]),
                        ),
                        Icon(Icons.play_circle_fill_rounded, color: CN.audio, size: 30),
                      ]),
                    ).stagger(i++ % 14),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class DialoguePlayerScreen extends StatefulWidget {
  const DialoguePlayerScreen({super.key, required this.dialogue});
  final Map<String, dynamic> dialogue;
  @override
  State<DialoguePlayerScreen> createState() => _DialoguePlayerScreenState();
}

class _DialoguePlayerScreenState extends State<DialoguePlayerScreen> {
  bool _playingAll = false;
  int _current = -1;
  int _run = 0;

  List<Map<String, dynamic>> get _lines => (widget.dialogue['lines'] as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();

  VoiceSelection _sel(Map<String, dynamic> l) => VoiceSelection(slot: l['slot'] as String, emotion: l['emotion'] as String, effect: (l['effect'] as String?) ?? 'none');

  Future<void> _playAll() async {
    final vs = VoiceService.maybe;
    if (vs == null) return;
    final run = ++_run;
    setState(() => _playingAll = true);
    for (var i = 0; i < _lines.length; i++) {
      if (!mounted || run != _run) return;
      final l = _lines[i];
      setState(() => _current = i);
      final done = Completer<void>();
      void listener() {
        final pb = vs.state.value;
        if (pb.key == l['ja'] && !pb.playing && !pb.loading && !done.isCompleted) done.complete();
        if (pb.key != l['ja'] && !done.isCompleted) done.complete();
      }

      await vs.speak(SpeakRequest(l['ja'] as String, clipId: l['id'] as String, voice: _sel(l), character: true));
      vs.state.addListener(listener);
      await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
      vs.state.removeListener(listener);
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
  void initState() {
    super.initState();
    // the mini-player's «next sentence» walks this dialogue's lines in order
    final lines = _lines;
    VoiceQueue.I.set(this, [for (final l in lines) l['ja'] as String], [
      for (final l in lines) () => SpeakRequest(l['ja'] as String, clipId: l['id'] as String, voice: _sel(l), character: true),
    ]);
  }

  @override
  void dispose() {
    _run++;
    VoiceQueue.I.clear(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = VoiceCatalog.cached;
    return Scaffold(
      appBar: AppBar(title: Text(widget.dialogue['title_fa'] as String), actions: const [VoiceMenuButton()]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          Row(children: [
            Expanded(child: Text(widget.dialogue['cast_fa'] as String, style: TextStyle(color: CN.text.withValues(alpha: 0.7)))),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: CN.audio, foregroundColor: CN.onAudio),
              onPressed: _playingAll ? _stop : _playAll,
              icon: Icon(_playingAll ? Icons.stop_rounded : Icons.play_arrow_rounded),
              label: Text(_playingAll ? 'توقف' : 'پخش کامل'),
            ),
          ]),
          const SizedBox(height: 8),
          const MecariToggles(),
          const SizedBox(height: 10),
          for (final (i, l) in _lines.indexed)
            AnimatedContainer(
              duration: CN.medium,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: BoxDecoration(
                color: CN.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: i == _current ? CN.audio : Colors.transparent, width: 1.4),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Icon(Icons.person_rounded, size: 16, color: CN.accent.withValues(alpha: 0.9)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      [
                        if (cat != null) cat.slotLabelFa(cat.slot(l['slot'] as String)),
                        if (cat != null) cat.emotionsFa[l['emotion']] ?? '',
                        if (l['effect'] != null) '✦ افکت',
                      ].where((x) => x.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 11.5, color: CN.accent.withValues(alpha: 0.9)),
                    ),
                  ),
                ]),
                const SizedBox(height: 4),
                KaraokeBlock(japanese: l['ja'] as String, persian: l['fa'] as String, tokens: tokensFromJson(l['tok'] as List?), clipId: l['id'] as String, voice: _sel(l), character: true, jaSize: 18, trailing: DnaButton(l['ja'] as String)),
              ]),
            ).stagger(i),
        ],
      ),
    );
  }
}
