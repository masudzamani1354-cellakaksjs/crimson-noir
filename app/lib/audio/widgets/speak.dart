// Voice UI pieces used everywhere Japanese appears: the turquoise animated speaker, repeat / loop / slow
// controls, the «صدای جایگزین» badge, and the karaoke view (Japanese + romaji + Persian in sync).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'voice_sheet.dart';

import '../../app/theme.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import '../karaoke.dart';
import '../voice_prefs.dart';
import '../voice_service.dart';
import '../../features/readings/mecari/mecari_device.dart';
import '../../features/readings/mecari/mecari_models.dart';
import '../../features/readings/mecari/mecari_widgets.dart';
import '../../core/platform/desktop.dart';
import '../../core/mode/app_side.dart';

/// Voice colours, all from the ACTIVE theme (CN tokens): the speaker uses the theme's audio colour (turquoise in
/// Crimson Noir), the karaoke highlight the theme accent, the picker outline the readable accent text colour.
class VoiceColors {
  static Color get turquoise => CN.audio;
  static Color get onTurquoise => CN.onAudio;
  static Color get turquoiseDeep {
    final h = HSLColor.fromColor(CN.audio);
    return h.withLightness((h.lightness * 0.62).clamp(0.0, 1.0)).toColor();
  }
  static Color get karaoke => CN.accent;
  static Color get onKaraoke => CN.onAccent;
  static Color get pickerOutline => CN.accentText;
}

/// The animated turquoise speaker. Tap = play / stop; long-press = choose voice, emotion and effect.
class SpeakButton extends StatefulWidget {
  const SpeakButton({super.key, required this.request, this.size = 40, String? tooltip}) : _tooltip = tooltip;
  final SpeakRequest Function() request;
  final double size;
  final String? _tooltip;
  String get tooltip => _tooltip ?? tr('پخش صدا', '声を聞く');

  @override
  State<SpeakButton> createState() => _SpeakButtonState();
}

class _SpeakButtonState extends State<SpeakButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  String? _key;

  @override
  void didUpdateWidget(SpeakButton old) {
    super.didUpdateWidget(old);
    _key = null;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return SizedBox(width: widget.size, height: widget.size);
    final key = _key ??= widget.request().key;
    // rebuild only when THIS button's state changes (not on every position tick of any playback: the old
    // ValueListenableBuilder rebuilt every button on screen ~5×/s while anything played — lag on long lists)
    return PlaybackSelector<(bool, bool, String, String?)>(
      select: (pb) => pb.key == key ? (pb.playing || pb.loading, pb.loading, pb.engine.isEmpty ? '' : engineLabelFa(pb.engine, fallback: pb.fallback), pb.error) : (false, false, '', null),
      builder: (context, sel) {
        final pb = (active: sel.$1, loading: sel.$2, engine: sel.$3, error: sel.$4);
        final active = pb.active;
        if (active && !_c.isAnimating) _c.repeat();
        if (!active && _c.isAnimating) {
          _c.stop();
          _c.value = 0;
        }
        return Tooltip(
          message: pb.error != null ? pb.error! : active && pb.engine.isNotEmpty ? '${widget.tooltip} · ${pb.engine}' : widget.tooltip,
          child: GestureDetector(
            child: InkResponse(
              radius: widget.size * 0.7,
              onTap: () => vs.toggle(widget.request()),
              // long-press any speaker button → the global voice sheet (speed, pitch, volume, styles…)
              onLongPress: () => showVoiceSheet(context),
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final t = _c.value;
                  return SizedBox(
                    width: widget.size,
                    height: widget.size,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        // which engine is speaking, small and clear (never a silent engine switch)
                        if (active && !pb.loading && pb.engine.isNotEmpty)
                          Positioned(
                            bottom: -widget.size * 0.28,
                            child: IgnorePointer(
                              child: Text(pb.engine, key: const Key('engine-label'), maxLines: 1, style: TextStyle(fontSize: 9, color: VoiceColors.turquoise, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        // a missing voice model (or an engine failure) is said, never covered by another voice
                        if (!active && pb.error != null)
                          Positioned(
                            bottom: -widget.size * 0.28,
                            child: IgnorePointer(
                              child: Text(tr('خطای صدا', '声のエラー'), key: const Key('voice-error-label'), maxLines: 1, style: TextStyle(fontSize: 9, color: CN.errorText, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        if (active)
                          for (final k in const [0.0, 0.5])
                            Opacity(
                              opacity: (1 - ((t + k) % 1)) * 0.55,
                              child: Container(
                                width: widget.size * (0.7 + 0.5 * ((t + k) % 1)),
                                height: widget.size * (0.7 + 0.5 * ((t + k) % 1)),
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: VoiceColors.turquoise, width: 2)),
                              ),
                            ),
                        AnimatedContainer(
                          duration: CN.fast,
                          width: widget.size * 0.82,
                          height: widget.size * 0.82,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [VoiceColors.turquoise, VoiceColors.turquoiseDeep], begin: Alignment.topLeft, end: Alignment.bottomRight),
                            boxShadow: [BoxShadow(color: VoiceColors.turquoise.withValues(alpha: active ? 0.55 : 0.25), blurRadius: active ? 14 : 6)],
                          ),
                          child: pb.loading
                              ? Padding(padding: EdgeInsets.all(widget.size * 0.22), child: CircularProgressIndicator(strokeWidth: 2.2, color: VoiceColors.onTurquoise))
                              : Transform.scale(
                                  scale: active ? 1 + 0.08 * math.sin(t * math.pi * 2) : 1,
                                  child: Icon(active ? Icons.graphic_eq_rounded : Icons.volume_up_rounded, color: VoiceColors.onTurquoise, size: widget.size * 0.46),
                                ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Repeat ⟳, loop ∞ and slow 🐢 for the last played item, plus the fallback badge (shown inside the voice picker).
class AudioControls extends StatelessWidget {
  const AudioControls({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([vs.prefs, vs.state]),
      builder: (context, _) {
        final pb = vs.state.value;
        Widget chip(IconData icon, String label, bool on, VoidCallback onTap) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: AnimatedContainer(
              duration: CN.fast,
              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: 6),
              decoration: BoxDecoration(
                color: on ? VoiceColors.turquoise.withValues(alpha: 0.18) : CN.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: on ? VoiceColors.turquoise : CN.text.withValues(alpha: 0.12)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 16, color: on ? VoiceColors.turquoise : CN.text.withValues(alpha: 0.8)),
                if (!compact) ...[const SizedBox(width: 4), Text(label, style: const TextStyle(fontSize: 12))],
              ]),
            ),
          ),
        );
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 6,
          children: [
            chip(Icons.replay_rounded, tr('تکرار', 'くり返し'), false, vs.repeat),
            chip(Icons.all_inclusive_rounded, tr('حلقه', 'ループ'), vs.prefs.loop, () => vs.prefs.setLoop(!vs.prefs.loop)),
            chip(Icons.slow_motion_video_rounded, tr('آهسته', 'ゆっくり'), vs.prefs.slow, () => vs.prefs.setSlow(!vs.prefs.slow)),
            if (pb.fallback) const FallbackBadge(),
            if (pb.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(pb.error!, style: TextStyle(fontSize: 11.5, color: CN.errorText)),
              ),
          ],
        );
      },
    );
  }
}

class FallbackBadge extends StatelessWidget {
  const FallbackBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10), border: Border.all(color: CN.accent.withValues(alpha: 0.6))),
    child: Text(tr('صدای جایگزین', '代わりの声'), style: TextStyle(fontSize: 11.5, color: CN.accentText, fontWeight: FontWeight.w700)),
  );
}

/// Japanese sentence + exact romaji (+ Persian) with a speaker; while it plays, the spoken word lights up in
/// electric yellow in all three lines. [tokens] may come precomputed (bundled content); otherwise the
/// on-device romaji engine provides them. [segmentsFa] aligns Persian chunks to Japanese chunks.
class KaraokeBlock extends StatelessWidget {
  const KaraokeBlock({
    super.key,
    required this.japanese,
    this.persian,
    this.tokens,
    this.clipId,
    this.clipSlotSuffix = false,
    this.voice,
    this.segmentsJa = const [],
    this.segmentsFa = const [],
    this.jaSize = 19,
    this.romajiSize = 14.5,
    this.faSize = 15,
    this.showControls = false,
    this.trailing,
    this.character = false,
  });

  /// A story character's own voice: the app-wide downloaded voice does not replace it.
  final bool character;
  final String japanese;
  final String? persian;
  final List<KToken>? tokens;
  final String? clipId;
  final bool clipSlotSuffix;
  final VoiceSelection? voice;
  final List<String> segmentsJa;
  final List<String> segmentsFa;
  final double jaSize, romajiSize, faSize;
  final bool showControls;
  final Widget? trailing;

  SpeakRequest _req() => SpeakRequest(japanese, clipId: clipId, clipSlotSuffix: clipSlotSuffix, voice: voice, character: character);

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    final content = tokens != null ? _body(context, tokens!) : FutureBuilder<RomajiResult>(
      future: RomajiMemo.of(japanese),
      builder: (context, snap) {
        final r = snap.data;
        if (r == null) return _plain(context);
        return _body(context, [for (final t in r.tokens) KToken(t.surface, t.uncertain ? '${t.surface}?' : t.romaji, toHiragana(t.reading ?? (isKana(t.surface) ? t.surface : '')))], engine: r);
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: content),
            const SizedBox(width: 8),
            if (vs != null) SpeakButton(request: _req),
            ?trailing,
          ],
        ),
        if (showControls) const Padding(padding: EdgeInsets.only(top: 6), child: AudioControls(compact: true)),
      ],
    );
  }

  // Bundled content brings its own exact tokens: their romaji is shown as is (never the engine's guess over it).
  Widget _plain(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (tokens != null) ...[
      Directionality(textDirection: TextDirection.ltr, child: JaText(japanese, size: jaSize)),
      _romajiLine(tokens!, -1),
    ] else
      JaWithRomajiPlain(japanese, jaSize: jaSize, romajiSize: romajiSize),
    if (persian != null) FaText(persian!, size: faSize, color: CN.text.withValues(alpha: 0.85)),
  ]);

  Widget _body(BuildContext context, List<KToken> toks, {RomajiResult? engine}) {
    final vs = VoiceService.maybe;
    if (vs == null) return _plain(context);
    return PlaybackSelector<Playback?>(
      // only the block that is playing follows the position ticks; every other block stays still
      select: (pb) => pb.key == japanese && (pb.playing || pb.loading) ? pb : null,
      builder: (context, sel) {
        final pb = sel ?? const Playback();
        final mine = pb.key == japanese && (pb.playing || pb.loading);
        if (!mine) {
          // not playing: the full romaji widget (ambiguity choices, uncertain marks)
          // Mecari readings for bundled content (exact text): ruby over kanji + pitch-accent line, per the switches
          final mec = Mecari.staticLookup(japanese);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (tokens != null) ...[
              if (mec != null) _MecariJa(mec, jaSize) else JaText(japanese, size: jaSize),
              _romajiLine(toks, -1),
            ] else
              JaWithRomajiPlain(japanese, jaSize: jaSize, romajiSize: romajiSize),
            if (mec != null) MecariReading(mec, jaSize: jaSize, showJapanese: false),
            if (persian != null) FaText(persian!, size: faSize, color: CN.text.withValues(alpha: 0.85)),
          ]);
        }
        int idx;
        if (pb.charPos >= 0) {
          idx = tokenAtChar(toks, pb.charPos);
        } else {
          final spans = pb.moras.isNotEmpty ? tokenSpans(toks, pb.moras) : estimateSpans(toks, pb.durMs);
          idx = activeToken(spans, pb.posMs);
        }
        final seg = segmentForToken(toks, idx, segmentsJa);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _jaLine(toks, idx),
          _romajiLine(toks, idx),
          if (persian != null) _faLine(seg, pb.playing),
        ]);
      },
    );
  }

  static TextStyle _hl(TextStyle s) => s.copyWith(color: VoiceColors.onKaraoke, background: Paint()..color = VoiceColors.karaoke);

  Widget _jaLine(List<KToken> toks, int idx) {
    final st = JaText.style(size: jaSize);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text.rich(TextSpan(children: [
        for (var i = 0; i < toks.length; i++) TextSpan(text: toks[i].surface, style: i == idx ? _hl(st) : st),
      ])),
    );
  }

  Widget _romajiLine(List<KToken> toks, int idx) {
    final st = RomajiText.style(romajiSize);
    final spans = <InlineSpan>[];
    var prev = '';
    for (var i = 0; i < toks.length; i++) {
      final piece = toks[i].romaji;
      if (piece.trim().isEmpty) continue;
      if (prev.isNotEmpty && needsRomajiSpace(prev, piece)) spans.add(TextSpan(text: ' ', style: st));
      spans.add(TextSpan(text: piece, style: i == idx ? _hl(st) : (piece.endsWith('?') ? st.copyWith(color: CN.primaryText) : st)));
      prev = piece;
    }
    return Directionality(textDirection: TextDirection.ltr, child: Text.rich(TextSpan(children: spans)));
  }

  Widget _faLine(int seg, bool playing) {
    final st = TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: faSize, height: 1.9, color: CN.text.withValues(alpha: 0.9));
    if (segmentsFa.isEmpty || seg < 0) {
      return Directionality(textDirection: TextDirection.rtl, child: Text(persian!, style: playing ? _hl(st) : st));
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Text.rich(TextSpan(children: [
        for (var i = 0; i < segmentsFa.length; i++) TextSpan(text: '${segmentsFa[i]} ', style: i == seg ? _hl(st) : st),
      ])),
    );
  }
}

/// Tokens from bundled content (`tok`: [[surface, romaji, kana], …] made by the romaji engine at build time).
List<KToken> tokensFromJson(List<dynamic>? tok) => [
  for (final t in tok ?? const []) KToken((t as List)[0] as String, t[1] as String, t[2] as String),
];

/// The Japanese line of a karaoke block: with furigana when it is switched on and Mecari has readings.
class _MecariJa extends StatelessWidget {
  const _MecariJa(this.a, this.size);
  final MecariAnalysis a;
  final double size;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: MecariPrefs.furigana,
        builder: (context, on, _) => on && a.hasReadings ? FuriganaText(a, size: size) : JaText(a.text, size: size),
      );
}


/// The engine names shown while something plays.
/// With [fallback], the engine is standing in for the chosen voice («جایگزین»).
String engineLabelFa(String engine, {bool fallback = false}) {
  final l = switch (engine) {
    'clip' => tr('صدای ضبط‌شده', '録音ずみの声'),
    'voicevox' => 'VOICEVOX $onDeviceFa',
    'edge' => tr('آنلاین (Edge)', 'オンライン（Edge）'),
    'gemini' => tr('آنلاین (Gemini)', 'オンライン（Gemini）'),
    'piper' => 'Piper $onDeviceFa',
    'phone' => trp('صدای $deviceFa', '端末《たんまつ》の声'),
    'irodori' => 'Irodori',
    _ => engine,
  };
  return fallback ? tr('$l · جایگزین', '$l・代わり') : l;
}

/// Rebuilds [builder] only when [select] of the voice playback state changes (== on the selected value).
class PlaybackSelector<T> extends StatefulWidget {
  const PlaybackSelector({super.key, required this.select, required this.builder});
  final T Function(Playback pb) select;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<PlaybackSelector<T>> createState() => _PlaybackSelectorState<T>();
}

class _PlaybackSelectorState<T> extends State<PlaybackSelector<T>> {
  VoiceService? _vs;
  late T _v;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _vs = VoiceService.maybe;
    _vs?.state.addListener(_on);
    _v = widget.select(_vs?.state.value ?? const Playback());
  }

  void _on() {
    final v = widget.select(_vs!.state.value);
    if (v != _v && mounted) setState(() => _v = v);
  }

  @override
  void didUpdateWidget(PlaybackSelector<T> old) {
    super.didUpdateWidget(old);
    if (VoiceService.maybe != _vs) {
      _vs?.state.removeListener(_on);
      _attach();
    } else {
      _v = widget.select(_vs?.state.value ?? const Playback());
    }
  }

  @override
  void dispose() {
    _vs?.state.removeListener(_on);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _v);
}
