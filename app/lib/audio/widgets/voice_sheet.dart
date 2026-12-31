// The global voice sheet: long-press ANY speaker button (or the mini-player) → one sheet for every voice:
//   speed · pitch · volume · auto-play · repeat · pause/resume
//   quick female / male switch (Japanese voice and Persian voice)
//   the voice's real styles, per engine — VOICEVOX: the speaker's own styles (the catalog's native emotions, or
//   the downloaded model's styles of the same speaker), Edge: Nanami / Keita and Dilara / Farid, Piper: the installed
//   Persian offline voices, Gemini: the Persian emotion layer (only when the user picks Gemini; daily quota)
// Age rule (voice_policy.dart): a seductive style is never offered on a minor / school persona.
// Every label follows the side: Persian on the Persian-speaker side, Japanese on the Japanese-speaker side.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';
import '../../core/widgets/ja_text.dart';
import '../engines/voicevox_device.dart';
import '../fa/fa_voices.dart';
import '../fa/piper_device.dart';
import '../voice_models.dart';
import '../voice_policy.dart';
import '../voice_prefs.dart';
import '../voice_service.dart';
import 'fa_speak.dart' show FaVoiceSection;

/// Japanese voice of [gender] ('f' / 'm') with the same age group when there is one (else the first of it).
Future<void> setJapaneseVoiceGender(VoicePrefs prefs, VoiceService vs, String gender) async {
  final cur = vs.catalog.slot(prefs.selection.slot);
  if (cur.gender == gender && prefs.packVoice == null && prefs.neuralVoice == null) return;
  final same = vs.catalog.slots.where((s) => s.gender == gender && s.age == cur.age).firstOrNull ??
      vs.catalog.slots.where((s) => s.gender == gender && s.age == 'young').firstOrNull ??
      vs.catalog.slots.firstWhere((s) => s.gender == gender);
  // an emotion the new speaker may not use (seductive on a minor) falls back to neutral
  final emo = emotionAllowed(same.speaker, prefs.selection.emotion) ? prefs.selection.emotion : 'neutral';
  if (prefs.neuralVoice != null) await prefs.setNeuralVoice(gender == 'm' ? 'ja-JP-KeitaNeural' : 'ja-JP-NanamiNeural');
  if (prefs.packVoice != null) await prefs.setPackVoice(null);
  await prefs.setSelection(prefs.selection.copyWith(slot: same.id, emotion: emo));
}

/// Persian voice of [gender] on every Persian engine (Edge Dilara/Farid, Gemini's two voices, an installed Piper
/// voice of that gender).
Future<void> setPersianVoiceGender(FaVoicePrefs fp, String gender, {Set<String> piperInstalled = const {}}) async {
  fp.edgeVoice = kEdgeFaVoices.firstWhere((v) => v.gender == gender, orElse: () => kEdgeFaVoices.first).id;
  fp.geminiVoice = kGeminiFaVoices.firstWhere((v) => v.gender == gender).id;
  final p = kPiperFaVoices.where((v) => v.gender == gender && piperInstalled.contains(v.id)).firstOrNull;
  if (p != null) fp.piperVoice = p.id;
}

/// Current Japanese voice gender ('f' / 'm').
String japaneseVoiceGender(VoicePrefs prefs, VoiceService vs) {
  final n = prefs.neuralVoice;
  if (n != null) return n.contains('Keita') ? 'm' : 'f';
  try {
    return vs.catalog.slot(prefs.selection.slot).gender;
  } catch (_) {
    return 'f';
  }
}

Future<void> showVoiceSheet(BuildContext context) async {
  final vs = VoiceService.maybe;
  if (vs == null) return;
  final fp = await FaVoicePrefs.load();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.95,
      builder: (c, scroll) => VoiceSheet(vs: vs, fp: fp, scroll: scroll),
    ),
  );
}

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, required this.vs, required this.fp, this.scroll});
  final VoiceService vs;
  final FaVoicePrefs fp;
  final ScrollController? scroll;
  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  VoicePrefs get p => widget.vs.prefs;
  List<PackVoice> _packStyles = const [];
  Set<String> _piper = const {};

  @override
  void initState() {
    super.initState();
    p.addListener(_r);
    widget.fp.addListener(_r);
    widget.vs.state.addListener(_r);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final pv = p.packVoice;
      if (pv != null) {
        final installed = await VoicevoxDevice.instance.installedModels();
        final all = await VoiceModels.voices(installed, modelsDir: await VoicevoxDevice.instance.modelsDir());
        _packStyles = [for (final v in all) if (v.speaker == pv.speaker && styleAllowed(v.speaker, v.styleName)) v];
      }
    } catch (_) {}
    try {
      _piper = await PiperDevice.instance.installedIds();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    p.removeListener(_r);
    widget.fp.removeListener(_r);
    widget.vs.state.removeListener(_r);
    super.dispose();
  }

  bool get ja => isJaSide;
  TextStyle _st(double s, {FontWeight w = FontWeight.w400, Color? c}) => ja ? JaText.style(size: s, weight: w, color: c ?? CN.text) : TextStyle(fontSize: s, fontWeight: w, color: c ?? CN.text);
  Widget _l(String fa, String jaText, {double size = 14, FontWeight w = FontWeight.w600, Color? c}) =>
      ja ? RubyLabel(jaText, style: _st(size, w: w, c: c)) : Text(fa, style: _st(size, w: w, c: c));

  Widget _head(String fa, String jaText) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: _l(fa, jaText, size: 15, w: FontWeight.w800, c: CN.accentText));

  Widget _slider(String key, String fa, String jaText, double v, double min, double max, int div, String Function(double) show, ValueChanged<double> set) => Row(children: [
        SizedBox(width: 74, child: _l(fa, jaText, size: 13)),
        Expanded(child: Slider(key: Key(key), value: v.clamp(min, max), min: min, max: max, divisions: div, label: show(v), onChanged: set)),
        SizedBox(width: 44, child: Text(show(v), textAlign: TextAlign.end, textDirection: TextDirection.ltr, style: _st(12.5, w: FontWeight.w700))),
      ]);

  @override
  Widget build(BuildContext context) {
    final vs = widget.vs;
    final fp = widget.fp;
    final st = vs.state.value;
    final speeds = VoicePrefs.speeds;
    final si = speeds.indexWhere((s) => (s - p.rate).abs() < 0.06);
    final g = japaneseVoiceGender(p, vs);
    // Edge Persian is Farid only, so the gender shown follows the Gemini voice (which keeps both genders)
    final fg = kGeminiFaVoices.firstWhere((v) => v.id == fp.geminiVoice, orElse: () => kGeminiFaVoices.first).gender;
    final slot = vs.catalog.slots.isEmpty ? null : vs.catalog.slot(p.selection.slot);
    final emotions = slot == null
        ? const <String>[]
        : [for (final e in slot.emotions.keys) if (e == 'neutral' || (slot.emotions[e]!.native && emotionAllowed(slot.speaker, e))) e];
    return Material(
      key: const Key('voice-sheet'),
      color: Colors.transparent,
      child: ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          Icon(Icons.tune_rounded, color: CN.accentText),
          const SizedBox(width: 8),
          Expanded(child: _l('تنظیم صدا (همه‌جای برنامه)', '声の設定《せってい》（アプリ全体《ぜんたい》）', size: 17, w: FontWeight.w800)),
          if (st.playing || vs.paused)
            IconButton.filledTonal(
              key: const Key('voice-sheet-pause'),
              tooltip: vs.paused ? (ja ? '再開' : 'ادامه') : (ja ? '一時停止' : 'مکث'),
              icon: Icon(vs.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
              onPressed: () => vs.paused ? vs.resume() : vs.pause(),
            ),
        ]),
        _head('سرعت، زیر و بمی، بلندی', '速《はや》さ・高《たか》さ・音量《おんりょう》'),
        _slider('voice-speed', 'سرعت', '速《はや》さ', si < 0 ? 2 : si.toDouble(), 0, speeds.length - 1.0, speeds.length - 1, (v) => '${speeds[v.round()]}×', (v) => p.setRate(speeds[v.round()])),
        _slider('voice-pitch', 'زیر و بمی', '声《こえ》の高《たか》さ', p.pitch, -1, 1, 8, (v) => v == 0 ? '0' : (v > 0 ? '+${(v * 100).round()}' : '${(v * 100).round()}'), p.setPitch),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 74, bottom: 4),
          child: _l('روی صداهای ژاپنی (VOICEVOX، Edge) و صدای گوشی؛ صداهای فارسی، Gemini و کلیپ‌های آماده با زیر و بمی طبیعی خودشان می‌خوانند.', '日本語の声（VOICEVOX・Edge）と端末《たんまつ》の声に効《き》きます。ペルシア語の声・Gemini・録音《ろくおん》ずみ音声は自然な高さのままです。', size: 11.5, w: FontWeight.w400, c: CN.textDim),
        ),
        _slider('voice-volume', 'بلندی', '音量《おんりょう》', p.volume, 0.2, 1, 8, (v) => '${(v * 100).round()}%', p.setVolume),
        SwitchListTile(
          key: const Key('voice-autoplay'),
          contentPadding: EdgeInsets.zero,
          title: _l('پخش خودکار جواب‌ها و جمله‌های تازه', '新《あたら》しい答《こた》えや文《ぶん》を自動《じどう》で読《よ》む'),
          value: p.autoPlay,
          onChanged: p.setAutoPlay,
        ),
        SwitchListTile(
          key: const Key('voice-repeat'),
          contentPadding: EdgeInsets.zero,
          title: _l('تکرار (پشت سر هم)', 'くりかえし'),
          value: p.loop,
          onChanged: p.setLoop,
        ),
        _head('زن یا مرد', '女性《じょせい》・男性《だんせい》'),
        Row(children: [
          SizedBox(width: 90, child: _l('صدای ژاپنی', '日本語《にほんご》の声', size: 13)),
          SegmentedButton<String>(
            key: const Key('voice-gender-ja'),
            segments: [
              ButtonSegment(value: 'f', label: Text(ja ? '女性' : 'زن'), icon: const Icon(Icons.face_3_rounded)),
              ButtonSegment(value: 'm', label: Text(ja ? '男性' : 'مرد'), icon: const Icon(Icons.face_rounded)),
            ],
            selected: {g},
            onSelectionChanged: (s) => setJapaneseVoiceGender(p, vs, s.first),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          SizedBox(width: 90, child: _l('صدای فارسی', 'ペルシア語《ご》の声', size: 13)),
          SegmentedButton<String>(
            key: const Key('voice-gender-fa'),
            segments: [
              ButtonSegment(value: 'f', label: Text(ja ? '女性' : 'زن'), icon: const Icon(Icons.face_3_rounded)),
              ButtonSegment(value: 'm', label: Text(ja ? '男性' : 'مرد'), icon: const Icon(Icons.face_rounded)),
            ],
            selected: {fg},
            onSelectionChanged: (s) => setPersianVoiceGender(fp, s.first, piperInstalled: _piper),
          ),
        ]),
        _head('حالت صدا (فقط حالت‌های واقعی هر موتور)', '声のスタイル（エンジンにある本物《ほんもの》だけ）'),
        if (_packStyles.isNotEmpty) ...[
          _l('VOICEVOX دانلودی — ${p.packVoice!.speaker}', 'ダウンロードした VOICEVOX — ${p.packVoice!.speaker}', size: 12.5, c: CN.textDim),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final v in _packStyles)
              ChoiceChip(
                key: Key('voice-style-pack-${v.style}'),
                label: Text(v.styleFa),
                selected: p.packVoice == v,
                onSelected: (_) => p.setPackVoice(v),
              ),
          ]),
          const SizedBox(height: 8),
        ] else if (slot != null && p.neuralVoice == null) ...[
          _l('VOICEVOX — ${slot.speaker}', 'VOICEVOX — ${slot.speaker}', size: 12.5, c: CN.textDim),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in emotions)
              ChoiceChip(
                key: Key('voice-style-$e'),
                label: Text(vs.catalog.emotionsFa[e] ?? e),
                selected: p.selection.emotion == e,
                onSelected: (_) => p.setSelection(p.selection.copyWith(emotion: e)),
              ),
          ]),
          const SizedBox(height: 8),
        ],
        _l('Edge آنلاین (ژاپنی)', 'Edge オンライン（日本語《にほんご》）', size: 12.5, c: CN.textDim),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(key: const Key('voice-edge-off'), label: Text(ja ? 'VOICEVOX（端末）' : 'VOICEVOX (روی دستگاه)'), selected: p.neuralVoice == null, onSelected: (_) => p.setNeuralVoice(null)),
          ChoiceChip(key: const Key('voice-edge-nanami'), label: Text(ja ? 'ななみ（女性）' : 'نانامی (زن)'), selected: p.neuralVoice == 'ja-JP-NanamiNeural', onSelected: (_) => p.setNeuralVoice('ja-JP-NanamiNeural')),
          ChoiceChip(key: const Key('voice-edge-keita'), label: Text(ja ? 'けいた（男性）' : 'کیتا (مرد)'), selected: p.neuralVoice == 'ja-JP-KeitaNeural', onSelected: (_) => p.setNeuralVoice('ja-JP-KeitaNeural')),
        ]),
        const SizedBox(height: 10),
        _l('صدای فارسی: موتور، گوینده و (فقط Gemini) احساس', 'ペルシア語の声：エンジン・話《はな》す人・（Gemini だけ）気持ち', size: 12.5, c: CN.textDim),
        const FaVoiceSection(key: Key('voice-sheet-fa')),
        const SizedBox(height: 6),
        _l('قانون سن: حالت‌های اغواگر هیچ‌وقت برای شخصیت‌های زیر ۱۸ سال یا دانش‌آموز نشان داده نمی‌شود.', '年齢《ねんれい》のルール：18歳未満《みまん》や学生《がくせい》のキャラクターには、セクシーなスタイルは出しません。', size: 11.5, w: FontWeight.w400, c: CN.textDim),
      ]),
    );
  }
}
