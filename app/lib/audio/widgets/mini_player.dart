// The global mini-player: a small bar over every screen while the app's voice plays (or is paused, or just
// finished — it stays until ✕): what is playing, pause / play, repeat, next sentence (when the screen has a list), speed, close.
// Long-press it → the global voice sheet. Hidden until something plays, and after ✕.
// Motion: slides in; reduced motion → appears without animation.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../media_controls.dart';
import '../voice_prefs.dart';
import '../voice_service.dart';
import 'voice_sheet.dart';

class MiniPlayerHost extends StatefulWidget {
  const MiniPlayerHost({super.key, required this.child, required this.navigatorContext});
  final Widget child;

  /// A context under the app's Navigator (the voice sheet opens there).
  final BuildContext? Function() navigatorContext;
  @override
  State<MiniPlayerHost> createState() => _MiniPlayerHostState();
}

class _MiniPlayerHostState extends State<MiniPlayerHost> {
  VoiceService? _vs;
  bool _visible = false;
  String? _dismissedKey;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    final vs = VoiceService.maybe;
    if (vs == null || vs == _vs) return;
    _vs?.state.removeListener(_on);
    _vs = vs;
    vs.state.addListener(_on);
  }

  void _on() {
    final vs = _vs;
    if (vs == null || !mounted) return;
    final st = vs.state.value;
    final active = st.playing || st.loading || vs.paused;
    // stays after the end (play = hear it again) until ✕; a new item brings it back
    if (active && st.key != _dismissedKey && vs.lastRequest != null && !_visible) setState(() => _visible = true);
  }

  @override
  void dispose() {
    _vs?.state.removeListener(_on);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _attach();
    final vs = _vs;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final bottom = MediaQuery.viewPaddingOf(context).bottom + (MediaQuery.viewInsetsOf(context).bottom > 0 ? MediaQuery.viewInsetsOf(context).bottom + 6 : 84);
    return Stack(children: [
      Positioned.fill(child: widget.child),
      if (vs != null)
        AnimatedPositioned(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          left: 12,
          right: 12,
          bottom: _visible ? bottom : -120,
          child: _visible
              ? MiniPlayer(
                  vs: vs,
                  onClose: () {
                    _dismissedKey = vs.state.value.key;
                    unawaited(MediaControls.I.command('stop'));
                    setState(() => _visible = false);
                  },
                  onSheet: () {
                    final c = widget.navigatorContext();
                    if (c != null) unawaited(showVoiceSheet(c));
                  },
                  onDna: (text) {
                    // Sentence DNA of what is playing (both sides: a Japanese line for Persian speakers, a Persian line
                    // for Japanese speakers); the player keeps going
                    final c = widget.navigatorContext();
                    if (c != null) unawaited(GoRouter.of(c).push(miniPlayerDnaPath(text)));
                  },
                )
              : const SizedBox.shrink(),
        ),
    ]);
  }
}

/// The Sentence DNA route for the mini-player's current text (one sentence, at most 300 characters like the tool).
String miniPlayerDnaPath(String text) {
  var t = text.replaceAll('\n', ' ').trim();
  if (t.length > 300) t = t.substring(0, 300);
  return Uri(path: '/study/dna', queryParameters: {'text': t}).toString();
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.vs, required this.onClose, required this.onSheet, this.onDna});
  final VoiceService vs;
  final VoidCallback onClose, onSheet;

  /// Opens Sentence DNA on the text being played (null = no button).
  final void Function(String text)? onDna;

  @override
  Widget build(BuildContext context) {
    final ja = isJaSide;
    return ValueListenableBuilder<Playback>(
      valueListenable: vs.state,
      builder: (context, st, _) {
        final r = vs.lastRequest;
        final text = r?.text.replaceAll('\n', ' ') ?? '';
        final playing = st.playing || st.loading;
        final hasNext = VoiceQueue.I.hasNext(st.key);
        final prog = st.durMs > 0 ? (st.posMs / st.durMs).clamp(0.0, 1.0) : null;
        final speeds = VoicePrefs.speeds;
        final rate = vs.prefs.rate;
        return Material(
          key: const Key('mini-player'),
          elevation: 8,
          color: CN.surfaceHigh,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onLongPress: onSheet,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (prog != null) LinearProgressIndicator(value: prog.toDouble(), minHeight: 2, color: CN.audio, backgroundColor: Colors.transparent),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 2, 4),
                child: Row(children: [
                  Icon(Icons.graphic_eq_rounded, size: 18, color: CN.audio),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: r?.lang == 'fa' ? TextDirection.rtl : TextDirection.ltr,
                      style: TextStyle(fontSize: 13, color: CN.text, fontFamilyFallback: const [CN.jaFont, 'Noto Sans JP']),
                    ),
                  ),
                  IconButton(
                    key: const Key('mini-repeat'),
                    tooltip: ja ? 'もう一度' : 'تکرار',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.replay_rounded, size: 20),
                    onPressed: () => MediaControls.I.command('previous'),
                  ),
                  IconButton(
                    key: const Key('mini-play'),
                    tooltip: playing ? (ja ? '一時停止' : 'مکث') : (ja ? '再生' : 'پخش'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    onPressed: () => MediaControls.I.command(playing ? 'pause' : 'play'),
                  ),
                  IconButton(
                    key: const Key('mini-next'),
                    tooltip: ja ? '次の文' : 'جمله‌ی بعد',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.skip_next_rounded, size: 22),
                    onPressed: hasNext ? () => MediaControls.I.command('next') : null,
                  ),
                  if (onDna != null && text.trim().isNotEmpty)
                    IconButton(
                      key: const Key('mini-dna'),
                      tooltip: ja ? '文のDNA' : 'دی‌ان‌ای جمله',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.account_tree_rounded, size: 19),
                      onPressed: () => onDna!(text),
                    ),
                  TextButton(
                    key: const Key('mini-speed'),
                    style: TextButton.styleFrom(minimumSize: const Size(40, 32), padding: const EdgeInsets.symmetric(horizontal: 4), visualDensity: VisualDensity.compact),
                    onPressed: () {
                      final i = speeds.indexWhere((s) => (s - rate).abs() < 0.06);
                      vs.prefs.setRate(speeds[(i + 1) % speeds.length]);
                    },
                    child: Text('${(rate * 100).round() / 100}×', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: CN.accentText)),
                  ),
                  IconButton(
                    key: const Key('mini-close'),
                    tooltip: ja ? '閉じる' : 'بستن',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: onClose,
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
