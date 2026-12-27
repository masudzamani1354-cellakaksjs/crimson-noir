// Play button for Persian text (every Persian meaning/translation in the app) and the Persian voice sheet.
// Tap = play / stop (audio is made only on this tap). Long-press = choose the Persian voice: engine, speaker and,
// for the online Gemini voice only, a real emotion. The engine that speaks is shown under the button.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/platform/desktop.dart' show piperPlatformSupported;
import '../fa/fa_voices.dart';
import '../fa/piper_device.dart';
import '../packs.dart';
import '../voice_service.dart';
import 'speak.dart';

class FaSpeakButton extends StatelessWidget {
  const FaSpeakButton(this.text, {super.key, this.size = 30, this.tooltip = 'خواندن فارسی'});
  final String text;
  final double size;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty || VoiceService.maybe == null) return const SizedBox.shrink();
    return GestureDetector(
      onLongPress: () => showFaVoiceSheet(context),
      child: SpeakButton(
        key: const Key('fa-speak'),
        size: size,
        tooltip: tooltip,
        request: () => SpeakRequest(text, lang: 'fa', key: 'fa:$text'),
      ),
    );
  }
}

Future<void> showFaVoiceSheet(BuildContext context) async {
  final prefs = await FaVoicePrefs.load();
  final installed = await PiperDevice.instance.installedIds().catchError((_) => <String>{});
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FaVoiceSheet(prefs: prefs, piperInstalled: installed),
  );
}

class FaVoiceSheet extends StatelessWidget {
  const FaVoiceSheet({super.key, required this.prefs, required this.piperInstalled});
  final FaVoicePrefs prefs;
  final Set<String> piperInstalled;

  static const _sample = 'سلام! این صدای فارسی برنامه است.';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final title = TextStyle(fontWeight: FontWeight.w800, color: CN.accentText, fontSize: 14.5);
        final dim = TextStyle(fontSize: 12, color: CN.textDim, height: 1.6);
        Widget preview(FaEngine e, String voice, {String emotion = 'neutral'}) => SpeakButton(
              size: 30,
              tooltip: 'شنیدن نمونه',
              request: () => SpeakRequest(_sample, lang: 'fa', key: 'fa-preview:${e.name}:$voice:$emotion', fa: FaSpec(e, voice: voice, emotion: emotion)),
            );
        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('صدای فارسی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.text)),
                  const SizedBox(height: 6),
                  Text('هر جمله فقط با یک موتور خوانده می‌شود و اسم موتور زیر دکمه می‌آید. اگر موتور انتخاب‌شده کار نکند، خطا را می‌بینید و صدای دیگری جایش پخش نمی‌شود.', style: dim),
                  const SizedBox(height: 12),
                  Text('موتور', style: title),
                  for (final e in FaEngine.values.where((e) => e != FaEngine.piper || piperPlatformSupported))
                    RadioListTile<FaEngine>(
                      key: Key('fa-engine-${e.name}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: e,
                      groupValue: prefs.engine,
                      onChanged: (v) => prefs.engine = v!,
                      title: Text(e.fa, style: const TextStyle(fontSize: 14)),
                    ),
                  if (piperPlatformSupported) const Divider(),
                  if (piperPlatformSupported) Text('آفلاین (Piper)', style: title),
                  if (piperPlatformSupported)
                  for (final v in kPiperFaVoices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<String>(value: v.id, groupValue: prefs.piperVoice, onChanged: (x) => prefs.piperVoice = x!),
                      title: Text(v.nameFa),
                      subtitle: Text(piperInstalled.contains(v.id) ? '${v.noteFa} · دانلود شده' : '${v.noteFa} · دانلود نشده (${(v.bytes / 1e6).round()} مگابایت)', style: dim),
                      trailing: piperInstalled.contains(v.id)
                          ? preview(FaEngine.piper, v.id)
                          : TextButton(
                              onPressed: () {
                                final pack = packById(v.packId);
                                if (pack != null) PackManager.instance.install(pack).catchError((_) {});
                                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('دانلود «${v.nameFa}» شروع شد (بسته‌های دانلودی).')));
                              },
                              child: const Text('دانلود'),
                            ),
                    ),
                  const Divider(),
                  Text('آنلاین رایگان (Edge)', style: title),
                  Text('بدون حالت احساسی: سرویس رایگان Edge برای فارسی سبک صدا ندارد.', style: dim),
                  for (final v in kEdgeFaVoices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<String>(value: v.id, groupValue: prefs.edgeVoice, onChanged: (x) => prefs.edgeVoice = x!),
                      title: Text(v.nameFa),
                      trailing: preview(FaEngine.edge, v.id),
                    ),
                  const Divider(),
                  Text('با احساس (Gemini آنلاین)', style: title),
                  Text('تنها منبعی که در فارسی واقعاً با احساس می‌خواند. سهمیهٔ رایگانش در روز محدود است (نامحدود نیست)؛ هر جمله‌ای که یک بار ساخته شود روی گوشی و سرور می‌ماند و بار دوم سهمیه مصرف نمی‌کند. با انتخاب یک حالت، همان جمله با Gemini خوانده می‌شود.', style: dim),
                  for (final v in kGeminiFaVoices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<String>(value: v.id, groupValue: prefs.geminiVoice, onChanged: (x) => prefs.geminiVoice = x!),
                      title: Text(v.nameFa),
                    ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final e in ['neutral', ...kFaEmotionStyle.keys])
                        ChoiceChip(
                          key: Key('fa-emotion-$e'),
                          label: Text(kFaEmotionFa[e] ?? e),
                          selected: prefs.emotion == e,
                          // tap the selected one again → back to normal
                          onSelected: (_) => prefs.emotion = prefs.emotion == e ? 'neutral' : e,
                        ),
                    ],
                  ),
                  if (prefs.emotion != 'neutral') ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Text('نمونهٔ حالت «${kFaEmotionFa[prefs.emotion]}»', style: dim)),
                      preview(FaEngine.gemini, prefs.geminiVoice, emotion: prefs.emotion),
                    ]),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
