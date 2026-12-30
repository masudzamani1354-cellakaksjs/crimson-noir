// Offline, pre-voiced tourist phrasebook (airport, hotel, restaurant, train, shopping, doctor, emergency,
// directions, small talk). Every phrase plays offline in a female or male voice with karaoke highlighting.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import 'content.dart';
import '../../audio/widgets/fa_speak.dart';
import '../readings/mecari/mecari_widgets.dart';
import '../study/dna_sheet.dart' show DnaButton;

class PhrasebookScreen extends StatefulWidget {
  const PhrasebookScreen({super.key});
  @override
  State<PhrasebookScreen> createState() => _PhrasebookScreenState();
}

class _PhrasebookScreenState extends State<PhrasebookScreen> {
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
              actions: const [VoiceMenuButton()],
              bottom: scen.isEmpty
                  ? null
                  : TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      indicatorColor: CN.primary,
                      tabs: [for (final s in scen) Tab(text: '${s['icon']} ${s['fa']}')],
                    ),
            ),
            body: scen.isEmpty
                ? const Center(child: CNLoader(size: 22))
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
                      ]),
                    ),
                    const Padding(padding: EdgeInsets.fromLTRB(16, 2, 16, 2), child: MecariToggles()),
                    Expanded(
                      child: TabBarView(children: [
                        for (final s in scen)
                          Builder(builder: (context) {
                            final items = [
                              for (final it in (s['items'] as List).cast<Map>())
                                if (_q.isEmpty || (it['fa'] as String).contains(_q) || (it['ja'] as String).contains(_q)) it,
                            ];
                            // lazy: only the cards on screen are built (a keystroke in the search no longer rebuilds them all)
                            return ListView.builder(
                              padding: cnPagePadding(context, top: 8),
                              itemCount: items.length,
                              itemBuilder: (context, i) {
                                final card = _PhraseCard(line: JaLine.fromJson(items[i].cast<String, dynamic>()));
                                return Padding(padding: const EdgeInsets.only(bottom: 10), child: i < 12 ? card.stagger(i) : card);
                              },
                            );
                          }),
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
  const _PhraseCard({required this.line});
  final JaLine line;
  @override
  Widget build(BuildContext context) {
    // the app-wide voice (speaker icon in the app bar); clips exist for the two default voices, other voices are
    // synthesised (and fall back to a clip offline)
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(textDirection: TextDirection.rtl, children: [Expanded(child: Text(line.fa, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700), textDirection: TextDirection.rtl)), FaSpeakButton(line.fa, size: 28)]),
        const SizedBox(height: 6),
        KaraokeBlock(japanese: line.ja, tokens: line.tokens, clipId: line.id, clipSlotSuffix: true, jaSize: 18, trailing: DnaButton(line.ja)),
        if (line.en != null) Text(line.en!, style: TextStyle(fontSize: 12, color: CN.text.withValues(alpha: 0.5)), textDirection: TextDirection.ltr),
      ]),
    );
  }
}
