// The ONE voice picker of the app (user feedback 2026-12-25): every screen that plays audio has a single small
// frosted voice chip ([VoiceMenuButton]) that opens this frosted-glass sheet; the choice applies app-wide.
// Sections: the current voice with preview, slow / loop / repeat, every speaker × style of the DOWNLOADED voice
// models (on-device VOICEVOX, recommended natural voices first, each with preview), the ready-made catalog voices
// (gender / age / special), speaking style (emotion), effect and engine.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../dsp/effects.dart';
import '../engines/voicevox_device.dart';
import '../engines/world_morph.dart';
import '../voice_catalog.dart';
import '../../core/api/api_client.dart';
import '../voice_descriptions.dart';
import '../voice_models.dart';
import '../voice_policy.dart';
import '../voice_prefs.dart';
import '../voice_service.dart';
import 'fa_speak.dart' show FaVoiceSection;
import 'speak.dart';
import '../../core/platform/desktop.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Preview of a catalog voice: its emotion's sentence, played from the bundled clip of exactly that slot × emotion when
/// there is no effect (offline, the real voice), otherwise synthesised through the normal engine chain. It always
/// previews the catalog voice itself, even while a downloaded voice is the app-wide choice.
SpeakRequest previewRequest(VoiceCatalog cat, VoiceSelection v, String key) {
  final (ja, clip, emo) = cat.preview(v.slot, v.emotion);
  return SpeakRequest(ja, key: key, clipId: clip, voice: v.copyWith(emotion: emo), character: true);
}

/// Preview of a downloaded on-device voice (synthesised on the phone).
SpeakRequest packPreviewRequest(VoiceCatalog cat, PackVoice v, VoiceSelection sel) {
  // product rule (voice_policy.dart): a seductive preset is never previewed on a speaker that is not an official adult
  final s = emotionAllowed(v.speaker, sel.emotion) ? sel : sel.copyWith(emotion: 'neutral');
  final ja = cat.previewJa[s.emotion] ?? cat.previewJa['neutral'] ?? 'これは日本語の練習です。';
  return SpeakRequest(ja, key: 'preview:pack:${v.id}', pack: v, voice: s);
}

/// Every voice of the downloaded models (empty when this build has no on-device engine or nothing is downloaded).
Future<List<PackVoice>> installedPackVoices() async {
  try {
    if (!await VoicevoxDevice.instance.shipped()) return const [];
    final dir = await VoicevoxDevice.instance.modelsDir();
    final inst = await VoicevoxDevice.instance.installedModels();
    if (inst.isEmpty) return const [];
    return await VoiceModels.voices(inst, modelsDir: dir);
  } catch (_) {
    return const [];
  }
}

Future<void> showVoicePicker(BuildContext context) {
  final vs = VoiceService.maybe;
  if (vs == null) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    elevation: 0,
    backgroundColor: Colors.transparent,
    barrierColor: CN.bg.withValues(alpha: 0.28),
    builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: FrostedSheet(child: VoicePicker(service: vs))),
  );
}

/// Apple-like frosted glass: the page behind blurs through a translucent, rounded surface with a hairline edge.
class FrostedSheet extends StatelessWidget {
  const FrostedSheet({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    const r = BorderRadius.vertical(top: Radius.circular(28));
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            color: CN.surface.withValues(alpha: 0.74),
            border: Border.all(color: CN.text.withValues(alpha: 0.10), width: 0.8),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [CN.text.withValues(alpha: 0.06), CN.surface.withValues(alpha: 0.0)],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The app-wide voice chip (feedback 2026-12-25: the small icon was hard to notice). A frosted-glass pill with the
/// speaker icon and the CURRENT voice's name, always at the same place (the end of the app bar) on every screen
/// that plays audio; at least 48 dp tall. On the first visit it pulses three times (skipped under reduced motion) and
/// says «صدا را اینجا انتخاب کنید». Opens the frosted voice picker; the choice applies app-wide.
class VoiceMenuButton extends StatefulWidget {
  const VoiceMenuButton({super.key});
  static const hintedKey = 'voice_chip_hinted';

  /// The name shown on the chip: the downloaded voice's speaker, else the catalog voice's speaker.
  static String currentName(VoiceService vs) {
    final neural = vs.prefs.neuralVoice;
    if (neural != null) return VoiceDescriptions.cached.edge[neural]?.fa ?? neural;
    final pack = vs.prefs.packVoice;
    if (pack != null && pack.speaker.isNotEmpty) return pack.speaker;
    try {
      return vs.catalog.slot(vs.prefs.selection.slot).speaker;
    } catch (_) {
      return tr('صدا', '声');
    }
  }

  @override
  State<VoiceMenuButton> createState() => _VoiceMenuButtonState();
}

class _VoiceMenuButtonState extends State<VoiceMenuButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _hint = false;
  Timer? _hintTimer;
  final GlobalKey<TooltipState> _tip = GlobalKey<TooltipState>();

  /// Widest the chip may be at this screen width: narrow phones (360dp) keep room for the page title; below
  /// [iconOnlyBelow] only the speaker icon is shown (the name stays in the tooltip and semantics).
  static double maxChipWidth(double screenWidth) => screenWidth < 400 ? 108 : 168;
  static const double iconOnlyBelow = 330;

  @override
  void initState() {
    super.initState();
    if (VoiceService.maybe == null) return;
    SharedPreferences.getInstance().then((p) async {
      if (p.getBool(VoiceMenuButton.hintedKey) ?? false) return;
      await p.setBool(VoiceMenuButton.hintedKey, true);
      if (!mounted) return;
      setState(() => _hint = true);
      // show the hint once (a tooltip, so it never takes room from the title)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tip.currentState?.ensureTooltipVisible();
      });
      if (!MediaQuery.of(context).disableAnimations) {
        await _pulse.repeat(count: 3);
        _pulse.value = 0;
      }
      if (!mounted) return;
      _hintTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _hint = false);
      });
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: vs.prefs,
      builder: (context, _) {
        final name = VoiceMenuButton.currentName(vs);
        final screenW = MediaQuery.sizeOf(context).width;
        final iconOnly = screenW < _VoiceMenuButtonState.iconOnlyBelow;
        final chip = Semantics(
          button: true,
          label: tr('انتخاب صدا: $name', '声をえらぶ：$name'),
          child: Tooltip(
            key: _tip,
            message: _hint ? tr('صدا را اینجا انتخاب کنید ($name)', 'ここで声をえらぶ（$name）') : tr('انتخاب صدا (برای همهٔ صفحه‌ها): $name', '声をえらぶ（全部の画面）：$name'),
            triggerMode: TooltipTriggerMode.longPress,
            child: InkWell(
              key: const Key('voice-menu'),
              borderRadius: BorderRadius.circular(24),
              onTap: () => showVoicePicker(context),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 48, minWidth: 48, maxWidth: _VoiceMenuButtonState.maxChipWidth(screenW)),
                child: Center(
                  widthFactor: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: AnimatedBuilder(
                        animation: _pulse,
                        builder: (context, child) {
                          final t = _pulse.isAnimating ? (1 - (2 * _pulse.value - 1).abs()) : 0.0;
                          return Container(
                            height: 40,
                            padding: EdgeInsetsDirectional.only(start: 8, end: iconOnly ? 8 : 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              color: Color.lerp(CN.surface.withValues(alpha: 0.62), CN.audio.withValues(alpha: 0.35), t),
                              border: Border.all(color: CN.audio.withValues(alpha: 0.55 + 0.45 * t), width: 1.2),
                              boxShadow: [BoxShadow(color: CN.audio.withValues(alpha: 0.18 + 0.4 * t), blurRadius: 8 + 10 * t)],
                            ),
                            child: child,
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: CN.audio),
                              child: Icon(Icons.volume_up_rounded, size: 17, color: CN.onAudio),
                            ),
                            if (!iconOnly) const SizedBox(width: 6),
                            if (!iconOnly) Flexible(
                              child: Text(
                                name,
                                key: const Key('voice-menu-name'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: CN.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: chip);
      },
    );
  }
}

class VoicePicker extends StatefulWidget {
  const VoicePicker({super.key, required this.service, this.embedded = false, this.installedLoader});
  final VoiceService service;
  final bool embedded;

  /// Loads the downloaded voices (tests pass their own).
  final Future<List<PackVoice>> Function()? installedLoader;

  @override
  State<VoicePicker> createState() => _VoicePickerState();
}

class _VoicePickerState extends State<VoicePicker> {
  late final Future<List<PackVoice>> _installed = (widget.installedLoader ?? installedPackVoices)();

  @override
  void initState() {
    super.initState();
    VoiceDescriptions.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  VoiceService get service => widget.service;

  @override
  Widget build(BuildContext context) {
    final cat = service.catalog;
    return ListenableBuilder(
      listenable: service.prefs,
      builder: (context, _) {
        final sel = service.prefs.selection;
        final pack = service.prefs.packVoice;
        final slot = cat.slot(sel.slot);
        final engine = service.prefs.engineFor(slot.id);
        void set(VoiceSelection s, {bool slotChosen = false}) {
          // a voice without the chosen emotion (e.g. «اغواگر» exists only on official adults, voice_policy.dart):
          // move to neutral when switching to it
          final target = cat.slot(s.slot);
          final p = slotChosen ? null : service.prefs.packVoice;
          final ok = target.emotions.containsKey(s.emotion) && (p == null || emotionAllowed(p.speaker, s.emotion));
          service.prefs.setSelection(ok ? s : s.copyWith(emotion: 'neutral'));
          if (slotChosen && service.prefs.packVoice != null) service.prefs.setPackVoice(null);
        }

        final jaSide = AppSide.of(context) == AppSide.ja;
        final neural = service.prefs.neuralVoice;
        final summary = [
          if (neural != null) tr('${VoiceDescriptions.cached.edge[neural]?.fa ?? neural} (آنلاین)', '${VoiceDescriptions.cached.edge[neural]?.fa ?? neural}（オンライン）') else pack?.labelFa ?? cat.slotLabelFa(slot),
          cat.emotionsFa[sel.emotion] ?? sel.emotion,
          if (sel.effect != 'none') effectById(sel.effect)?.fa ?? sel.effect,
        ].join(' / ');
        return Directionality(
          textDirection: AppSide.of(context).textDirection,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, widget.embedded ? 8 : 10, 16, sheetBottomInset(context)),
            children: [
              if (!widget.embedded)
                Center(child: Container(width: 40, height: 5, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: CN.text.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(3)))),
              Row(children: [
                Expanded(child: Text(tr('انتخاب صدا', '声をえらぶ'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                Text(tr('برای همه‌ی صفحه‌ها', '全部の画面で使う'), style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
              ]),
              // the side's TARGET language first: Japanese-speaker side → Persian voices on top, then Japanese
              if (jaSide) ...[
                const SizedBox(height: 8),
                _Glass(child: const Material(type: MaterialType.transparency, child: FaVoiceSection(key: Key('fa-voices-first')))),
                const SizedBox(height: 14),
                Text('日本語の声', key: const Key('ja-voices-header'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.text)),
              ],
              const SizedBox(height: 8),
              _Glass(
                child: Row(children: [
                  Expanded(child: Text(summary, key: const Key('voice-summary'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  SpeakButton(request: () => pack != null ? packPreviewRequest(cat, pack, sel) : previewRequest(cat, sel, 'preview:current')),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  pack != null ? trp('صدای $onDeviceFa (VOICEVOX:${pack.speaker}) — هر جمله روی خود $deviceFa ساخته می‌شود.', '端末《たんまつ》の声（VOICEVOX：${pack.speaker}）— 文はどれも端末《たんまつ》の中で作ります。') : tr('شخصیت: ${slot.speaker} — ${slot.credit}', 'キャラクター：${slot.speaker} — ${slot.credit}'),
                  style: TextStyle(fontSize: 11.5, color: CN.textFaint),
                ),
              ),
              const AudioControls(),
              _neuralSection(context),
              FutureBuilder<List<PackVoice>>(
                future: _installed,
                builder: (context, snap) => _packSection(context, snap.data, pack, sel, cat),
              ),
              _Section(title: tr('صداهای آماده (جنسیت)', '用意された声（性別）'), rows: [
                for (final g in const ['f', 'm'])
                  _Row(
                    label: loc(VoiceCatalog.gendersFa[g]!),
                    selected: pack == null && slot.gender == g && slot.age != 'special',
                    onTap: () => set(sel.copyWith(slot: (cat.find(g, slot.age == 'special' ? 'young' : slot.age) ?? cat.find(g, 'young')!).id), slotChosen: true),
                    preview: () => previewRequest(cat, sel.copyWith(slot: (cat.find(g, slot.age == 'special' ? 'young' : slot.age) ?? cat.find(g, 'young')!).id), 'preview:g$g'),
                  ),
                for (final s in cat.slots.where((s) => s.age == 'special'))
                  _Row(
                    label: s.labelFa != null ? loc(s.labelFa!) : s.id,
                    subtitle: s.speaker,
                    selected: pack == null && slot.id == s.id,
                    onTap: () => set(sel.copyWith(slot: s.id), slotChosen: true),
                    preview: () => previewRequest(cat, sel.copyWith(slot: s.id), 'preview:${s.id}'),
                  ),
              ]),
              _Section(title: tr('سن و رنگ صدا', '年齢《ねんれい》と声の感じ'), rows: [
                for (final a in cat.agesFa.entries)
                  if (cat.find(slot.gender, a.key) != null)
                    _Row(
                      label: a.value,
                      subtitle: cat.find(slot.gender, a.key)!.speaker,
                      selected: pack == null && slot.age == a.key,
                      onTap: () => set(sel.copyWith(slot: cat.find(slot.gender, a.key)!.id), slotChosen: true),
                      preview: () => previewRequest(cat, sel.copyWith(slot: cat.find(slot.gender, a.key)!.id), 'preview:a${a.key}'),
                    ),
              ]),
              // only the speaker's REAL VOICEVOX styles (no imitation with speed/pitch); a downloaded voice is
              // already one real style, chosen above. Tapping the selected style goes back to normal.
              if (pack == null)
                _Section(title: tr('حالت / سبک گفتار', '気持ち・話し方'), rows: [
                  for (final e in cat.emotionsFa.entries)
                    if (realStyleEmotions(slot).contains(e.key))
                      _Row(
                        label: e.value,
                        subtitle: e.key == 'neutral' ? tr('سبک عادی شخصیت', 'キャラクターのふつうの話し方') : tr('سبک واقعی VOICEVOX این شخصیت', 'このキャラクターの VOICEVOX の本当のスタイル'),
                        selected: sel.emotion == e.key,
                        onTap: () => set(sel.copyWith(emotion: sel.emotion == e.key ? 'neutral' : e.key)),
                        preview: () => previewRequest(cat, sel.copyWith(emotion: e.key), 'preview:e${e.key}'),
                      ),
                ]),
              for (final g in kEffectGroupsFa.entries)
                _Section(title: g.key == 'mood' ? tr('افکت', 'エフェクト') : tr('افکت · ${g.value}', 'エフェクト・${loc(g.value)}'), rows: [
                  for (final fx in kVoiceEffects.where((x) => x.group == g.key))
                    _Row(
                      label: fx.fa,
                      selected: sel.effect == fx.id,
                      onTap: () => set(sel.copyWith(effect: fx.id)),
                      preview: () => pack != null ? packPreviewRequest(cat, pack, sel.copyWith(effect: fx.id)) : previewRequest(cat, sel.copyWith(effect: fx.id), 'preview:x${fx.id}'),
                    ),
                ]),
              _Section(title: tr('موتور صدای آماده‌ی «${slot.speaker}»', '「${slot.speaker}」の用意された声のエンジン'), rows: [
                for (final e in VoiceEngine.values)
                  _Row(
                    label: e.fa,
                    selected: engine == e,
                    onTap: () => service.prefs.setEngineFor(slot.id, e),
                  ),
              ]),
              const SizedBox(height: 8),
              RubyLabel(
                tr('افکت‌ها روی خودِ $deviceFa و رایگان ساخته می‌شوند. با صدای دانلودشده، جمله‌های آماده هم با همان صدا $onDeviceFa ساخته و ذخیره می‌شوند؛ صدای آماده‌ی جمله‌های ثابت فقط برای صداهای آماده پخش می‌شود.', 'エフェクトは端末《たんまつ》の中で無料で作ります。ダウンロードした声なら、用意された文もその声で端末《たんまつ》の中で作って保存します。決まった文の録音ずみの声は、用意された声のときだけ流れます。'),
                style: TextStyle(fontSize: 11.5, color: CN.textFaint, height: 1.7),
              ),
              // Persian-speaker side: Japanese (the target) stays first; the Persian voices follow
              if (!jaSide) ...[
                const SizedBox(height: 16),
                _Glass(child: const Material(type: MaterialType.transparency, child: FaVoiceSection(key: Key('fa-voices-last')))),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _packSection(BuildContext context, List<PackVoice>? voices, PackVoice? current, VoiceSelection sel, VoiceCatalog cat) {
    if (voices == null) return const SizedBox.shrink();
    if (voices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: _Glass(
          child: Row(children: [
            Icon(Icons.download_for_offline_rounded, color: CN.audio),
            const SizedBox(width: 10),
            Expanded(child: Text(tr('صداهای بیشتر: مدل‌های صدای VOICEVOX را از «تنظیمات ← صدا» دانلود کنید تا اینجا با پیش‌نمایش دیده شوند.', 'もっと声がほしいときは、「設定 → 声」で VOICEVOX の音声モデルをダウンロードすると、ここで試し聞きできます。'), style: TextStyle(fontSize: 12.5, height: 1.7))),
          ]),
        ),
      );
    }
    final rec = voices.where((v) => kRecommendedVoices.contains(v.id)).toList();
    final bySpeaker = <String, List<PackVoice>>{};
    for (final v in voices) {
      (bySpeaker[v.speaker] ??= []).add(v);
    }
    Widget chip(PackVoice v, {bool showSpeaker = false}) {
      final on = current == v;
      return Container(
        key: Key('pack-${v.id}'),
        decoration: BoxDecoration(
          color: on ? VoiceColors.pickerOutline.withValues(alpha: 0.12) : CN.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? VoiceColors.pickerOutline : CN.text.withValues(alpha: 0.10), width: on ? 1.6 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => service.prefs.setPackVoice(on ? deselectedPackVoice(v, bySpeaker[v.speaker] ?? const []) : v),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(showSpeaker ? v.labelFa : v.styleFa, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
                if (styleTagFa(v.styleName) != null) ...[const SizedBox(width: 6), StyleTag(v.styleName)],
              ]),
            ),
          ),
          SpeakButton(request: () => packPreviewRequest(cat, v, sel), size: 30, tooltip: tr('پیش‌نمایش', '試し聞き')),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
        child: RubyLabel(tr('صداهای دانلودشده $onDeviceFa (${faCount(voices.length)} صدا)', '端末《たんまつ》にダウンロードした声（${voices.length} 種類）'), style: TextStyle(fontSize: 12.5, color: CN.textDim, fontWeight: FontWeight.w700)),
      ),
      _Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (rec.isNotEmpty) ...[
            Text(tr('پیشنهادی: طبیعی و تمیز', 'おすすめ：自然でクリア'), style: TextStyle(fontSize: 12, color: CN.accentText, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final v in rec) chip(v, showSpeaker: true)]),
            const SizedBox(height: 12),
          ],
          for (final e in bySpeaker.entries) ...[
            Text(e.key, style: const TextStyle(fontFamily: CN.jaFont, fontSize: 14, fontWeight: FontWeight.w700), textDirection: TextDirection.ltr),
            SpeakerBlurb(speaker: e.key, styles: [for (final v in e.value) v.styleName]),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final v in e.value) chip(v)]),
            const SizedBox(height: 10),
          ],
          if (current != null) StyleMixSection(service: service, current: current, voices: bySpeaker[current.speaker] ?? const [], sel: sel),
          if (current != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => service.prefs.setPackVoice(null),
                icon: const Icon(Icons.undo_rounded),
                label: Text(tr('برگشت به صدای آماده', '用意された声にもどす')),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// «صداهای طبیعی‌تر»: Microsoft Edge's neural Japanese voices, online through the app's server. Free but
/// unofficial (labelled so); when one fails the app plays its own voice instead.
const List<String> kNeuralVoices = ['ja-JP-NanamiNeural', 'ja-JP-KeitaNeural'];

extension on _VoicePickerState {
  Widget _neuralSection(BuildContext context) {
    final current = service.prefs.neuralVoice;
    final online = service.api is NeuralVoiceApi;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
        child: Text(tr('صداهای طبیعی‌تر', 'もっと自然な声'), style: TextStyle(fontSize: 12.5, color: CN.textDim, fontWeight: FontWeight.w700)),
      ),
      _Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            tr('آنلاین و رایگان، ولی غیررسمی (صداهای عصبی Microsoft Edge از راه سرور برنامه). ممکن است هر وقت از کار بیفتد؛ '
            'در آن صورت برنامه خودش با صدای دیگری همان متن را کامل می‌خواند.', 'オンラインで無料。ただし非公式です（Microsoft Edge のニューラル音声を、アプリのサーバー経由で使います）。いつ使えなくなるかわかりません。そのときはアプリが別の声で同じ文を最後まで読みます。'),
            key: const Key('neural-note'),
            style: TextStyle(fontSize: 11.5, color: CN.textFaint, height: 1.7),
          ),
          const SizedBox(height: 8),
          for (final id in kNeuralVoices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                key: Key('neural-$id'),
                decoration: BoxDecoration(
                  color: current == id ? VoiceColors.pickerOutline.withValues(alpha: 0.12) : CN.surface.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: current == id ? VoiceColors.pickerOutline : CN.text.withValues(alpha: 0.10), width: current == id ? 1.6 : 1),
                ),
                child: Row(children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: online ? () => service.prefs.setNeuralVoice(current == id ? null : id) : null,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(id.replaceAll('ja-JP-', '').replaceAll('Neural', ''), textDirection: TextDirection.ltr, style: TextStyle(fontWeight: current == id ? FontWeight.w800 : FontWeight.w600)),
                          SpeakerBlurb(speaker: id, description: VoiceDescriptions.cached.edge[id]),
                        ]),
                      ),
                    ),
                  ),
                  SpeakButton(
                    key: Key('neural-preview-$id'),
                    request: () => SpeakRequest(service.catalog.previewJa['neutral'] ?? 'これは日本語の練習です。', key: 'preview:neural:$id', neural: id),
                    size: 40,
                    tooltip: tr('پیش‌نمایش', '試し聞き'),
                  ),
                ]),
              ),
            ),
          if (!online) Text(tr('برای این صداها اتصال به سرور برنامه لازم است.', 'この声を使うには、アプリのサーバーへの接続が必要です。'), style: TextStyle(fontSize: 11.5, color: CN.textDim)),
        ]),
      ),
    ]);
  }
}

String faCount(int n) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  return '$n'.replaceAllMapped(RegExp(r'\d'), (m) => fa[int.parse(m[0]!)]);
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: CN.surface.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: CN.text.withValues(alpha: 0.07)),
    ),
    child: child,
  );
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
        child: RubyLabel(title, style: TextStyle(fontSize: 12.5, color: CN.textDim, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
      ),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: CN.surface.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.text.withValues(alpha: 0.07))),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) Divider(height: 1, indent: 14, endIndent: 14, color: CN.text.withValues(alpha: 0.06)),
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
              if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 11, color: CN.textFaint)),
            ]),
          ),
          if (selected) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Icon(Icons.check_rounded, color: VoiceColors.pickerOutline, size: 20)),
          if (preview != null) SpeakButton(request: preview!, size: 34, tooltip: tr('پیش‌نمایش', '試し聞き')),
        ]),
      ),
    ),
  );
}


/// A clear tag on a style chip: cheerful / playful styles and whisper styles (styleTagFa).
class StyleTag extends StatelessWidget {
  const StyleTag(this.styleName, {super.key});
  final String styleName;

  @override
  Widget build(BuildContext context) {
    final t = styleTagFa(styleName);
    if (t == null) return const SizedBox.shrink();
    final whisper = kWhisperStyles.contains(styleName);
    final c = whisper ? CN.audio : CN.accentText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8), border: Border.all(color: c.withValues(alpha: 0.5))),
      child: Text(t, style: TextStyle(fontSize: 10.5, color: c, fontWeight: FontWeight.w700)),
    );
  }
}

/// «ترکیب دو حالت»: blends a second style of the SAME speaker into the app-wide downloaded voice (a real WORLD
/// morph on the phone, world_morph.dart). Shown only when this build carries the WORLD library, never for a
/// speaker whose terms forbid morphing (Voidoll), never with a seductive style (voice_policy.dart, world_morph.dart).
class StyleMixSection extends StatefulWidget {
  const StyleMixSection({super.key, required this.service, required this.current, required this.voices, required this.sel});
  final VoiceService service;
  final PackVoice current;
  final List<PackVoice> voices;
  final VoiceSelection sel;

  @override
  State<StyleMixSection> createState() => _StyleMixSectionState();
}

class _StyleMixSectionState extends State<StyleMixSection> {
  late final Future<bool> _world = widget.service.worldAvailable();
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final cur = widget.current;
    final options = [
      for (final v in widget.voices)
        if (v.speaker == cur.speaker && canMixStyles(cur.speaker, cur.styleName, v.styleName) && styleAllowed(v.speaker, v.styleName)) v,
    ];
    if (options.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<bool>(
      future: _world,
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        final prefs = widget.service.prefs;
        final mix = prefs.packMix;
        final rate = _drag ?? mix?.rate ?? 0.5;
        return Padding(
          key: const Key('style-mix'),
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('ترکیب دو حالت «${cur.speaker}»', '「${cur.speaker}」の二つの気持ちを混ぜる'), style: TextStyle(fontSize: 12.5, color: CN.accentText, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            RubyLabel(tr('حالت دوم همین گوینده با حالت فعلی (${cur.styleFa}) روی خود $deviceFa ترکیب می‌شود.', '同じ話し手の別の気持ちを、今の気持ち（${cur.styleFa}）と端末《たんまつ》の中で混ぜます。'), style: TextStyle(fontSize: 11.5, color: CN.textFaint, height: 1.6)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in options)
                ChoiceChip(
                  key: Key('mix-${v.id}'),
                  selected: mix?.voice == v,
                  label: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(v.styleFa),
                    if (styleTagFa(v.styleName) != null) ...[const SizedBox(width: 6), StyleTag(v.styleName)],
                  ]),
                  onSelected: (on) => prefs.setPackMix(on ? PackMix(v, mix?.rate ?? 0.5) : null),
                ),
            ]),
            if (mix != null) ...[
              Row(children: [
                Text(cur.styleFa, style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    key: const Key('mix-slider'),
                    value: rate,
                    min: 0.1,
                    max: 0.9,
                    divisions: 8,
                    label: tr('${faCount((rate * 100).round())}٪ ${mix.voice.styleFa}', '${(rate * 100).round()}% ${mix.voice.styleFa}'),
                    onChanged: (r) => setState(() => _drag = r),
                    onChangeEnd: (r) async {
                      await prefs.setPackMix(PackMix(mix.voice, r));
                      if (mounted) setState(() => _drag = null);
                    },
                  ),
                ),
                Text(mix.voice.styleFa, style: const TextStyle(fontSize: 12)),
              ]),
              Row(children: [
                Expanded(child: Text(tr('${faCount((rate * 100).round())}٪ «${mix.voice.styleFa}»', '${(rate * 100).round()}%「${mix.voice.styleFa}」'), style: TextStyle(fontSize: 11.5, color: CN.textDim))),
                SpeakButton(request: () => packPreviewRequest(widget.service.catalog, cur, widget.sel), size: 30, tooltip: tr('پیش‌نمایش ترکیب', '混ぜた声を試し聞き')),
                TextButton(key: const Key('mix-off'), onPressed: () => prefs.setPackMix(null), child: Text(tr('بدون ترکیب', '混ぜない'))),
              ]),
            ],
          ]),
        );
      },
    );
  }
}

/// The emotions a slot offers: neutral plus each one the catalog maps to the speaker's own VOICEVOX style
/// (and allowed for that speaker by voice_policy.dart).
List<String> realStyleEmotions(VoiceSlot slot) => [
  'neutral',
  for (final e in slot.emotions.entries)
    if (e.key != 'neutral' && e.value.native && emotionAllowed(slot.speaker, e.key)) e.key,
];

/// Tapping the selected downloaded style deselects it: back to the same speaker's normal style (ノーマル) when it
/// is on the phone, otherwise off the downloaded voice entirely.
PackVoice? deselectedPackVoice(PackVoice v, List<PackVoice> sameSpeaker) {
  if (v.styleName == 'ノーマル') return null;
  for (final x in sameSpeaker) {
    if (x.styleName == 'ノーマル') return x;
  }
  return null;
}
