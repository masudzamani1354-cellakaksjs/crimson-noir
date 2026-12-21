import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../translation_details/result_view.dart';
import 'translator_controller.dart';


class TranslatorScreen extends StatelessWidget {
  const TranslatorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = TranslatorController.standard;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Hero(
              tag: 'feature-translator',
              child: Icon(Icons.translate_rounded, color: CN.crimson, size: 22),
            ),
            const SizedBox(width: 8),
            const Text('مترجم'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'حالت مانگا و داستان',
            onPressed: () => context.push('/manga'),
            icon: const Icon(Icons.auto_stories_outlined),
          ),
          const NetIndicator(compact: true),
        ],
      ),
      body: TranslatorBody(controller: c),
    );
  }
}

/// Shared by the standard translator and Manga mode.
class TranslatorBody extends StatefulWidget {
  const TranslatorBody({super.key, required this.controller, this.resultBuilder, this.hint, this.intro});
  final TranslatorController controller;
  final Widget Function(BuildContext, TranslationResult, int?)? resultBuilder;
  final String? hint;
  final Widget? intro;
  @override
  State<TranslatorBody> createState() => _TranslatorBodyState();
}

class _TranslatorBodyState extends State<TranslatorBody> {
  final _focus = FocusNode();
  Timer? _ticker;

  TranslatorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _lastState = c.state;
    c.addListener(_onChange);
  }

  final _resultKey = GlobalKey();
  final _scroll = ScrollController();
  TranslateState? _lastState;

  void _onChange() {
    if (c.isLoading && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else if (!c.isLoading) {
      _ticker?.cancel();
      _ticker = null;
    }
    // On a small phone the result (or the error / queued card) lands below the fold: bring it into
    // view when a translation ends, so the tap on «ترجمه کن» visibly does something.
    final was = _lastState;
    _lastState = c.state;
    final ended = (was == TranslateState.loading || was == TranslateState.idle) &&
        (c.state == TranslateState.done || c.state == TranslateState.error || c.state == TranslateState.queued);
    if (ended) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _resultKey.currentContext;
        if (ctx != null) {
          // the top of the result just under the app bar, with a little of the button above it
          Scrollable.ensureVisible(ctx, duration: CN.medium, curve: Curves.easeOutCubic, alignment: 0.08);
        } else if (_scroll.hasClients) {
          // not built yet (below the list's cache extent): go down to it
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: CN.medium, curve: Curves.easeOutCubic);
        }
      });
    }
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    _ticker?.cancel();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text;
    if (t == null || t.isEmpty) {
      if (mounted) showCnSnack(context, 'کلیپ‌بورد خالی است', icon: Icons.info_outline);
      return;
    }
    Haptics.tap();
    c.setInput(t);
  }

  void _translate() {
    _focus.unfocus();
    if (c.input.text.trim().isEmpty) {
      showCnSnack(context, 'اول متنی بنویسید یا بچسبانید', icon: Icons.edit_note_rounded);
      return;
    }
    c.translate();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final text = c.input.text;
        final words = text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;
        final isJa = text.isNotEmpty && !TranslatorController.looksPersian(text);
        var i = 0;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              controller: _scroll,
              padding: cnPagePadding(context),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (widget.intro != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: widget.intro!.stagger(i++)),
                _directionSelector().stagger(i++),
                const SizedBox(height: 12),
                // input card
                AnimatedContainer(
                  duration: CN.medium,
                  decoration: CN.card(
                    border: _focus.hasFocus ? CN.crimson.withValues(alpha: 0.6) : CN.line,
                    glow: _focus.hasFocus ? CN.crimson : null,
                    radius: 24,
                  ),
                  child: Column(
                    children: [
                      Focus(
                        onFocusChange: (_) => setState(() {}),
                        child: TextField(
                          key: const Key('translator-input'),
                          controller: c.input,
                          focusNode: _focus,
                          minLines: 5,
                          maxLines: 14,
                          textAlign: TextAlign.start,
                          textDirection: isJa ? TextDirection.ltr : TextDirection.rtl,
                          style: TextStyle(
                            fontFamily: isJa ? CN.jaFont : CN.faFont,
                            fontFamilyFallback: [isJa ? CN.faFont : CN.jaFont],
                            fontSize: 17,
                            height: 1.7,
                            color: CN.pearl,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.hint ?? 'متن ژاپنی یا فارسی را اینجا بنویسید یا بچسبانید…',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'چسباندن',
                              onPressed: _paste,
                              icon: Icon(Icons.content_paste_rounded, color: CN.pearlDim, size: 20),
                            ),
                            IconButton(
                              tooltip: 'پاک کردن',
                              onPressed: text.isEmpty
                                  ? null
                                  : () {
                                      Haptics.tap();
                                      c.clearInput();
                                    },
                              icon: Icon(Icons.backspace_outlined, color: text.isEmpty ? CN.pearlFaint : CN.pearlDim, size: 20),
                            ),
                            if (c.result != null)
                              IconButton(
                                tooltip: 'جابه‌جایی: ترجمه را به‌عنوان ورودی بگذار',
                                onPressed: () {
                                  Haptics.light();
                                  c.swap();
                                },
                                icon: Icon(Icons.swap_vert_rounded, color: CN.pearlDim, size: 22),
                              ),
                            Expanded(
                              child: Text(
                                '${faDigits(text.characters.length)} نویسه · ${faDigits(words)} واژه',
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: CN.pearlFaint),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ],
                  ),
                ).stagger(i++),
                const SizedBox(height: 12),
                _options().stagger(i++),
                const SizedBox(height: 16),
                PulseButton(
                  key: const Key('translate-button'),
                  label: 'ترجمه کن',
                  loading: c.isLoading,
                  onPressed: text.trim().isEmpty ? null : _translate,
                ).stagger(i++),
                if (c.isLoading)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          c.startedAt == null
                              ? ''
                              : '${faDigits(DateTime.now().difference(c.startedAt!).inSeconds)} ثانیه'
                                    '${text.length > 1500 ? ' · متن بلند بخش‌به‌بخش ترجمه می‌شود' : ''}',
                          style: TextStyle(fontSize: 12, color: CN.pearlFaint),
                        ),
                        TextButton(onPressed: c.cancel, child: const Text('لغو')),
                      ],
                    ),
                  ),
                _QueueBanner(),
                const SizedBox(height: 16),
                AnimatedSwitcher(
                  key: _resultKey,
                  duration: CN.slow,
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: _resultArea(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _directionSelector() => SizedBox(
    width: double.infinity,
    child: SegmentedButton<TranslateDirection>(
      key: const Key('direction-selector'),
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: TranslateDirection.auto, label: Text('خودکار'), icon: Icon(Icons.auto_awesome_rounded, size: 16)),
        ButtonSegment(value: TranslateDirection.jaFa, label: Text('ژاپنی→فارسی')),
        ButtonSegment(value: TranslateDirection.faJa, label: Text('فارسی→ژاپنی')),
      ],
      selected: {c.direction},
      onSelectionChanged: (s) {
        Haptics.tap();
        c.setDirection(s.first);
      },
    ),
  );

  Widget _options() => AnimatedSize(
    duration: CN.medium,
    curve: Curves.easeOutCubic,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: CN.card(radius: 18),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            if (c.showRegister)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.record_voice_over_outlined, size: 18, color: CN.pearlDim),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('لحن ژاپنی', style: TextStyle(fontSize: 14))),
                    SegmentedButton<String>(
                      key: const Key('register-toggle'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'formal', label: Text('رسمی')),
                        ButtonSegment(value: 'casual', label: Text('خودمانی')),
                      ],
                      selected: {c.register},
                      onSelectionChanged: (s) {
                        Haptics.tap();
                        c.setRegister(s.first);
                      },
                    ),
                  ],
                ),
              ).animate().fadeIn(duration: 250.ms).slideY(begin: -0.2, end: 0),
            SwitchListTile(
              key: const Key('literal-switch'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              secondary: Icon(Icons.format_list_numbered_rtl_rounded, size: 18, color: CN.pearlDim),
              title: const Text('ترجمه‌ی تحت‌اللفظی هم بده', style: TextStyle(fontSize: 14)),
              value: c.wantLiteral,
              onChanged: (v) {
                Haptics.tap();
                c.setWantLiteral(v);
              },
            ),
          ],
        ),
      ),
    ),
  );

  Widget _resultArea() {
    switch (c.state) {
      case TranslateState.loading:
        return Column(
          key: const ValueKey('loading'),
          children: [
            for (var k = 0; k < 3; k++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SkeletonCard(lines: k == 0 ? 2 : 4).stagger(k),
              ),
          ],
        );
      case TranslateState.error:
        return ErrorPanel(key: const ValueKey('error'), error: c.error!, onRetry: _translate);
      case TranslateState.queued:
        return _QueuedCard(key: const ValueKey('queued'), message: c.queuedMessage ?? '', kind: c.error?.kind);
      case TranslateState.done:
        final r = c.result!;
        return KeyedSubtree(
          key: ValueKey('done-${c.historyId}-${r.requestId}'),
          child:
              widget.resultBuilder?.call(context, r, c.historyId) ??
              TranslationResultView(result: r, historyId: c.historyId, showOpenDetails: true),
        );
      case TranslateState.idle:
        return Padding(
          key: const ValueKey('idle'),
          padding: const EdgeInsets.only(top: 8),
          child: GoldNote(
            title: 'نکته',
            text:
                'متن‌های بلند خودکار ترجمه و روماجی‌دار می‌شوند. برای تحلیل واژه‌به‌واژه و جایگزین‌ها، بعد از ترجمه روی هر جمله‌ی ژاپنی بزنید.',
          ),
        );
    }
  }
}

class _QueuedCard extends StatelessWidget {
  const _QueuedCard({super.key, required this.message, this.kind});
  final String message;
  final ApiErrorKind? kind;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(border: CN.gold.withValues(alpha: 0.5), glow: CN.gold),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.schedule_send_rounded, color: CN.gold)
                  .animate(onPlay: (c) => c.repeat())
                  .rotate(begin: -0.03, end: 0.03, duration: 600.ms, curve: Curves.easeInOut)
                  .then()
                  .rotate(begin: 0.03, end: -0.03, duration: 600.ms),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'در صف ترجمه',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: CN.gold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message, key: const Key('queued-message'), style: const TextStyle(height: 1.8)),
          if (kind != null && kind!.fixFa.isNotEmpty) ...[
            const SizedBox(height: 8),
            GoldNote(text: kind!.fixFa, icon: Icons.build_circle_outlined),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  Haptics.light();
                  final svc = AppServices.I;
                  final ok = await svc.connectivity.checkServer();
                  if (ok) {
                    await svc.queue.processAll();
                  } else if (context.mounted) {
                    showCnSnack(context, 'هنوز به سرور دسترسی نیست', icon: Icons.cloud_off_rounded, color: CN.crimson);
                  }
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('بررسی اتصال و ارسال'),
              ),
              OutlinedButton(onPressed: () => context.push('/reports'), child: const Text('چرا؟')),
            ],
          ),
        ],
      ),
    ).animate().fadeIn().scaleXY(begin: 0.97, end: 1);
  }
}

class _QueueBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final q = AppServices.I.queue;
    return ListenableBuilder(
      listenable: q,
      builder: (context, _) {
        final n = q.pendingCount;
        final f = q.failedCount;
        if (n == 0 && f == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: PressableCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            border: CN.gold.withValues(alpha: 0.35),
            onTap: () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true, showDragHandle: true, builder: (_) => const QueueSheet()),
            child: Row(
              children: [
                q.isRunning
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: CN.gold))
                    : const Icon(Icons.pending_actions_rounded, color: CN.gold, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    [
                      if (n > 0) '${faDigits(n)} ترجمه در صف؛ پس از اتصال خودکار ارسال می‌شود',
                      if (f > 0) '${faDigits(f)} مورد ناموفق',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                Icon(Icons.chevron_left_rounded, color: CN.pearlDim),
              ],
            ),
          ),
        ).animate().fadeIn().slideY(begin: -0.2, end: 0);
      },
    );
  }
}

/// Bottom sheet listing queued translations.
class QueueSheet extends StatelessWidget {
  const QueueSheet({super.key});
  @override
  Widget build(BuildContext context) {
    final q = AppServices.I.queue;
    return ListenableBuilder(
      listenable: q,
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('صف ترجمه‌ها', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  TextButton.icon(
                    onPressed: q.items.isEmpty || q.isRunning
                        ? null
                        : () async {
                            Haptics.light();
                            final ok = await AppServices.I.connectivity.checkServer();
                            if (ok) {
                              await q.processAll();
                            } else if (context.mounted) {
                              showCnSnack(context, 'هنوز به سرور دسترسی نیست', icon: Icons.cloud_off_rounded, color: CN.crimson);
                            }
                          },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('ارسال اکنون'),
                  ),
                ],
              ),
              if (q.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'صف خالی است.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: CN.pearlDim),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final it in q.items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          it.status == PendingStatus.failed ? Icons.error_outline : Icons.schedule_rounded,
                          color: it.status == PendingStatus.failed ? CN.crimson : CN.gold,
                        ),
                        title: Text(it.request.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                        subtitle: Text(
                          '${faTime(it.createdAt)}${it.lastErrorKind != null ? ' · ${ApiErrorKind.fromCode(it.lastErrorKind).titleFa}' : ''}',
                          style: TextStyle(fontSize: 12, color: CN.pearlFaint),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'تلاش دوباره',
                              onPressed: () => q.retry(it.id),
                              icon: const Icon(Icons.refresh_rounded, size: 20),
                            ),
                            IconButton(
                              tooltip: 'حذف از صف',
                              onPressed: () {
                                Haptics.tap();
                                q.remove(it.id);
                              },
                              icon: Icon(Icons.delete_outline_rounded, size: 20, color: CN.pearlDim),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
