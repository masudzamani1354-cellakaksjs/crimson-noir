// Offline, pre-voiced tourist phrasebook (airport, hotel, restaurant, train, shopping, doctor, emergency,
// directions, small talk). Every phrase plays offline in a female or male voice with karaoke highlighting.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/widgets/cn_widgets.dart';
import 'content.dart';

class PhrasebookScreen extends StatefulWidget {
  const PhrasebookScreen({super.key});
  @override
  State<PhrasebookScreen> createState() => _PhrasebookScreenState();
}

class _PhrasebookScreenState extends State<PhrasebookScreen> {
  String _voice = 'f_young';
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: ContentStore.load('phrasebook'),
      builder: (context, snap) {
        final scen = (snap.data?['scenarios'] as List?)?.cast<Map>() ?? const [];
        return DefaultTabController(
          length: scen.isEmpty ? 1 : scen.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('کتابچه‌ی سفر (آفلاین)'),
              bottom: scen.isEmpty
                  ? null
                  : TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      indicatorColor: CN.crimson,
                      tabs: [for (final s in scen) Tab(text: '${s['icon']} ${s['fa']}')],
                    ),
            ),
            body: scen.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: Row(children: [
                        Expanded(
                          child: TextField(
                            decoration: const InputDecoration(hintText: 'جستجو (فارسی یا ژاپنی)…', prefixIcon: Icon(Icons.search_rounded), isDense: true),
                            onChanged: (v) => setState(() => _q = v.trim()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SegmentedButton<String>(
                          segments: const [ButtonSegment(value: 'f_young', label: Text('زن')), ButtonSegment(value: 'm_adult', label: Text('مرد'))],
                          selected: {_voice},
                          onSelectionChanged: (s) => setState(() => _voice = s.first),
                        ),
                      ]),
                    ),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: AudioControls(compact: true)),
                    Expanded(
                      child: TabBarView(children: [
                        for (final s in scen)
                          ListView(
                            padding: cnPagePadding(context, top: 8),
                            children: [
                              for (final (i, it) in (s['items'] as List).cast<Map>().indexed)
                                if (_q.isEmpty || (it['fa'] as String).contains(_q) || (it['ja'] as String).contains(_q))
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _PhraseCard(line: JaLine.fromJson(it.cast<String, dynamic>()), voice: _voice).stagger(i % 12),
                                  ),
                            ],
                          ),
                      ]),
                    ),
                  ]),
          ),
        );
      },
    );
  }
}

class _PhraseCard extends StatelessWidget {
  const _PhraseCard({required this.line, required this.voice});
  final JaLine line;
  final String voice;
  @override
  Widget build(BuildContext context) {
    final sel = (VoiceService.maybe?.prefs.selection ?? const VoiceSelection()).copyWith(slot: voice, emotion: 'neutral', effect: 'none');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(line.fa, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700), textDirection: TextDirection.rtl),
        const SizedBox(height: 6),
        KaraokeBlock(japanese: line.ja, tokens: line.tokens, clipId: line.id, clipSlotSuffix: true, voice: sel, jaSize: 18),
        if (line.en != null) Text(line.en!, style: TextStyle(fontSize: 12, color: CN.pearl.withValues(alpha: 0.5)), textDirection: TextDirection.ltr),
      ]),
    );
  }
}
