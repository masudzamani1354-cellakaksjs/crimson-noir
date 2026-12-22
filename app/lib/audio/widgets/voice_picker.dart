// Voice picker: an iOS-style grouped settings table — جنسیت / سن / حالت گفتار / افکت / موتور — each row with its
// own preview button; the selected row gets a light-purple rounded-rectangle outline.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../dsp/effects.dart';
import '../voice_catalog.dart';
import '../voice_prefs.dart';
import '../voice_service.dart';
import 'speak.dart';

/// Preview of a voice: its emotion's sentence, played from the bundled clip of exactly that slot × emotion when
/// there is no effect (offline, the real voice), otherwise synthesised through the normal engine chain.
SpeakRequest previewRequest(VoiceCatalog cat, VoiceSelection v, String key) {
  final (ja, clip, emo) = cat.preview(v.slot, v.emotion);
  return SpeakRequest(ja, key: key, clipId: clip, voice: v.copyWith(emotion: emo));
}

Future<void> showVoicePicker(BuildContext context) {
  final vs = VoiceService.maybe;
  if (vs == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: CN.obsidian,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => FractionallySizedBox(heightFactor: 0.92, child: VoicePicker(service: vs)),
  );
}

class VoicePicker extends StatelessWidget {
  const VoicePicker({super.key, required this.service, this.embedded = false});
  final VoiceService service;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final cat = service.catalog;
    return ListenableBuilder(
      listenable: service.prefs,
      builder: (context, _) {
        final sel = service.prefs.selection;
        final slot = cat.slot(sel.slot);
        final engine = service.prefs.engineFor(slot.id);
        void set(VoiceSelection s) {
          // children never get "sultry": move to neutral when switching to a child voice
          final target = cat.slot(s.slot);
          service.prefs.setSelection(target.emotions.containsKey(s.emotion) ? s : s.copyWith(emotion: 'neutral'));
        }

        final summary = [
          cat.slotLabelFa(slot),
          cat.emotionsFa[sel.emotion] ?? sel.emotion,
          if (sel.effect != 'none') effectById(sel.effect)?.fa ?? sel.effect,
        ].join(' / ');
        return Directionality(
          textDirection: TextDirection.rtl,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, embedded ? 8 : 12, 16, sheetBottomInset(context)),
            children: [
              if (!embedded)
                Center(child: Container(width: 44, height: 5, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: CN.pearl.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(3)))),
              Text('انتخاب صدا', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(summary, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  SpeakButton(request: () => previewRequest(cat, sel, 'preview:current')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('شخصیت: ${slot.speaker} — ${slot.credit}', style: TextStyle(fontSize: 11.5, color: CN.pearl.withValues(alpha: 0.6))),
              ),
              _Section(title: 'جنسیت', rows: [
                for (final g in const ['f', 'm'])
                  _Row(
                    label: VoiceCatalog.gendersFa[g]!,
                    selected: slot.gender == g && slot.age != 'special',
                    onTap: () => set(sel.copyWith(slot: (cat.find(g, slot.age == 'special' ? 'young' : slot.age) ?? cat.find(g, 'young')!).id)),
                    preview: () => previewRequest(cat, sel.copyWith(slot: (cat.find(g, slot.age == 'special' ? 'young' : slot.age) ?? cat.find(g, 'young')!).id), 'preview:g$g'),
                  ),
                for (final s in cat.slots.where((s) => s.age == 'special'))
                  _Row(
                    label: s.labelFa ?? s.id,
                    selected: slot.id == s.id,
                    onTap: () => set(sel.copyWith(slot: s.id)),
                    preview: () => previewRequest(cat, sel.copyWith(slot: s.id), 'preview:${s.id}'),
                  ),
              ]),
              _Section(title: 'سن', rows: [
                for (final a in cat.agesFa.entries)
                  if (cat.find(slot.gender, a.key) != null)
                    _Row(
                      label: a.value,
                      subtitle: cat.find(slot.gender, a.key)!.speaker,
                      selected: slot.age == a.key,
                      onTap: () => set(sel.copyWith(slot: cat.find(slot.gender, a.key)!.id)),
                      preview: () => previewRequest(cat, sel.copyWith(slot: cat.find(slot.gender, a.key)!.id), 'preview:a${a.key}'),
                    ),
              ]),
              _Section(title: 'حالت / سبک گفتار', rows: [
                for (final e in cat.emotionsFa.entries)
                  if (slot.emotions.containsKey(e.key))
                    _Row(
                      label: e.value,
                      subtitle: slot.emotions[e.key]!.native ? 'سبک اصلی شخصیت' : 'ساخته‌شده با سرعت، زیر و بمی و آهنگ',
                      selected: sel.emotion == e.key,
                      onTap: () => set(sel.copyWith(emotion: e.key)),
                      preview: () => previewRequest(cat, sel.copyWith(emotion: e.key), 'preview:e${e.key}'),
                    ),
              ]),
              for (final g in kEffectGroupsFa.entries)
                _Section(title: g.key == 'mood' ? 'افکت' : 'افکت · ${g.value}', rows: [
                  for (final fx in kVoiceEffects.where((x) => x.group == g.key))
                    _Row(
                      label: fx.fa,
                      selected: sel.effect == fx.id,
                      onTap: () => set(sel.copyWith(effect: fx.id)),
                      preview: () => previewRequest(cat, sel.copyWith(effect: fx.id), 'preview:x${fx.id}'),
                    ),
                ]),
              _Section(title: 'موتور صدای این شخصیت', rows: [
                for (final e in VoiceEngine.values)
                  _Row(
                    label: e.fa,
                    selected: engine == e,
                    onTap: () => service.prefs.setEngineFor(slot.id, e),
                  ),
              ]),
              const SizedBox(height: 8),
              Text(
                'افکت‌ها روی خودِ گوشی و رایگان ساخته می‌شوند (روی صدای VOICEVOX روی گوشی یا Gemini). صدای آماده‌ی جمله‌های ثابت با صدای خودش پخش می‌شود.',
                style: TextStyle(fontSize: 11.5, color: CN.pearl.withValues(alpha: 0.6), height: 1.7),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});
  final String title;
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
        child: Text(title, style: TextStyle(fontSize: 12.5, color: CN.pearl.withValues(alpha: 0.55), fontWeight: FontWeight.w700, letterSpacing: 0.3)),
      ),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: CN.graphite, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) Divider(height: 1, indent: 14, endIndent: 14, color: CN.pearl.withValues(alpha: 0.06)),
          ],
        ]),
      ),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.selected, required this.onTap, this.subtitle, this.preview});
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final SpeakRequest Function()? preview;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: CN.fast,
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? VoiceColors.pickerOutline : Colors.transparent, width: 1.6),
          color: selected ? VoiceColors.pickerOutline.withValues(alpha: 0.08) : Colors.transparent,
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: TextStyle(fontSize: 15, fontWeight: selected ? FontWeight.w800 : FontWeight.w500)),
              if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 11, color: CN.pearl.withValues(alpha: 0.5))),
            ]),
          ),
          if (selected) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Icon(Icons.check_rounded, color: VoiceColors.pickerOutline, size: 20)),
          if (preview != null) SpeakButton(request: preview!, size: 34, tooltip: 'پیش‌نمایش'),
        ]),
      ),
    ),
  );
}
