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
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

class FaSpeakButton extends StatelessWidget {
  const FaSpeakButton(this.text, {super.key, this.size = 30, String? tooltip}) : _tooltip = tooltip;
  final String text;
  final double size;
  final String? _tooltip;
  String get tooltip => _tooltip ?? tr('خواندن فارسی', 'ペルシア語を読む');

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

/// The Persian voices as a section inside another list (the speaker-icon voice sheet): loads the saved choice and
/// the installed offline voices itself.
class FaVoiceSection extends StatefulWidget {
  const FaVoiceSection({super.key});
  @override
  State<FaVoiceSection> createState() => _FaVoiceSectionState();
}

class _FaVoiceSectionState extends State<FaVoiceSection> {
  late final Future<(FaVoicePrefs, Set<String>)> _load = () async {
    final p = await FaVoicePrefs.load();
    final i = await PiperDevice.instance.installedIds().catchError((_) => <String>{});
    return (p, i);
  }();
  @override
  Widget build(BuildContext context) => FutureBuilder<(FaVoicePrefs, Set<String>)>(
        future: _load,
        builder: (context, snap) {
          final d = snap.data;
          if (d == null) return const SizedBox(height: 8);
          return FaVoiceSheet(key: const Key('fa-voice-section'), prefs: d.$1, piperInstalled: d.$2, embedded: true);
        },
      );
}

class FaVoiceSheet extends StatelessWidget {
  const FaVoiceSheet({super.key, required this.prefs, required this.piperInstalled, this.embedded = false});
  final FaVoicePrefs prefs;
  final Set<String> piperInstalled;

  /// Inside another scrolling list (no own scroll view / safe area).
  final bool embedded;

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
              tooltip: tr('شنیدن نمونه', '見本を聞く'),
              request: () => SpeakRequest(_sample, lang: 'fa', key: 'fa-preview:${e.name}:$voice:$emotion', fa: FaSpec(e, voice: voice, emotion: emotion)),
            );
        final column = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('صدای فارسی', 'ペルシア語の声'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.text)),
                  const SizedBox(height: 6),
                  Text(tr('هر جمله فقط با یک موتور خوانده می‌شود و اسم موتور زیر دکمه می‌آید. اگر موتور انتخاب‌شده کار نکند، خطا را می‌بینید و صدای دیگری جایش پخش نمی‌شود.', '一つの文は一つのエンジンだけで読み、エンジンの名前をボタンの下に出します。えらんだエンジンが動かないときはエラーを出し、代わりに別の声で流すことはしません。'), style: dim),
                  const SizedBox(height: 12),
                  Text(tr('موتور', 'エンジン'), style: title),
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
                  const Divider(),
                  Text(tr('آنلاین رایگان (Edge) — دقیق‌ترین صدای فارسی', 'オンライン・無料（Edge）— いちばん正確なペルシア語の声'), style: title),
                  Text(tr('بدون حالت احساسی: سرویس رایگان Edge برای فارسی سبک صدا ندارد.', '気持ちの表現はなし：無料の Edge にはペルシア語の話し方のスタイルがありません。'), style: dim),
                  for (final v in kEdgeFaVoices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<String>(value: v.id, groupValue: prefs.edgeVoice, onChanged: (x) => prefs.edgeVoice = x!),
                      title: Text(v.nameFa),
                      trailing: preview(FaEngine.edge, v.id),
                    ),
                  if (piperPlatformSupported) const Divider(),
                  if (piperPlatformSupported) Text(tr('آفلاین (Piper)', 'オフライン（Piper）'), style: title),
                  if (piperPlatformSupported)
                  for (final v in kPiperFaVoices)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Radio<String>(value: v.id, groupValue: prefs.piperVoice, onChanged: (x) => prefs.piperVoice = x!),
                      title: Text(v.nameFa),
                      subtitle: Text(piperInstalled.contains(v.id) ? tr('${v.noteFa} · دانلود شده', '${v.noteFa}・ダウンロードずみ') : tr('${v.noteFa} · دانلود نشده (${(v.bytes / 1e6).round()} مگابایت)', '${v.noteFa}・未ダウンロード（${(v.bytes / 1e6).round()} MB）'), style: dim),
                      trailing: piperInstalled.contains(v.id)
                          ? preview(FaEngine.piper, v.id)
                          : TextButton(
                              onPressed: () {
                                final pack = packById(v.packId);
                                if (pack != null) PackManager.instance.install(pack).catchError((_) {});
                                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('دانلود «${v.nameFa}» شروع شد (بسته‌های دانلودی).', '「${v.nameFa}」のダウンロードを始めました（ダウンロード画面）。'))));
                              },
                              child: Text(tr('دانلود', 'ダウンロード')),
                            ),
                    ),
                  const Divider(),
                  Text(tr('با احساس (Gemini آنلاین)', '気持ちをこめて（Gemini・オンライン）'), style: title),
                  RubyLabel(tr('تنها منبعی که در فارسی واقعاً با احساس می‌خواند. سهمیهٔ رایگانش در روز محدود است (نامحدود نیست)؛ هر جمله‌ای که یک بار ساخته شود روی گوشی و سرور می‌ماند و بار دوم سهمیه مصرف نمی‌کند. با انتخاب یک حالت، همان جمله با Gemini خوانده می‌شود.', 'ペルシア語を本当に気持ちをこめて読めるのはこれだけです。無料で使える回数は1日ごとに決まっています（無制限ではありません）。一度作った文は端末《たんまつ》とサーバーに残るので、2回目からは回数を使いません。気持ちをえらぶと、その文を Gemini で読みます。'), style: dim),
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
                          label: Text(loc(kFaEmotionFa[e] ?? e)),
                          selected: prefs.emotion == e,
                          // tap the selected one again → back to normal
                          onSelected: (_) => prefs.emotion = prefs.emotion == e ? 'neutral' : e,
                        ),
                    ],
                  ),
                  if (prefs.emotion != 'neutral') ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Text(tr('نمونهٔ حالت «${kFaEmotionFa[prefs.emotion]}»', '気持ち「${loc(kFaEmotionFa[prefs.emotion] ?? '')}」の見本'), style: dim)),
                      preview(FaEngine.gemini, prefs.geminiVoice, emotion: prefs.emotion),
                    ]),
                  ],
                ],
              );
        if (embedded) return column;
        return Directionality(
          textDirection: AppSide.of(context).textDirection, // the sheet speaks the side's language
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: column,
            ),
          ),
        );
      },
    );
  }
}
