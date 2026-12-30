import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../audio/widgets/voice_picker.dart';
import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/platform/desktop.dart';
import '../../core/services.dart';
import '../../core/storage/app_database.dart';
import '../../core/widgets/cn_widgets.dart';
import '../translation_details/result_view.dart';
import 'translator_controller.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';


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
              child: Icon(Icons.translate_rounded, color: CN.primary, size: 22),
            ),
            const SizedBox(width: 8),
            RubyLabel(tr('مترجم', '翻訳《ほんやく》')),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('حالت مانگا و داستان', 'マンガ・物語モード'),
            onPressed: () => context.push('/manga'),
            icon: const Icon(Icons.auto_stories_outlined),
          ),
          const VoiceMenuButton(),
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
  final _pageFocus = FocusNode(debugLabel: 'translator-page');
  Timer? _ticker;

  TranslatorController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _lastState = c.state;
    c.addListener(_onChange);
    if (isDesktop) _focus.onKeyEvent = _onInputKey;
  }

  /// Desktop: Enter translates, Shift+Enter is a new line (an IME composition keeps its own Enter).
  KeyEventResult _onInputKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.enter && e.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isShiftPressed || kb.isAltPressed || c.input.value.composing.isValid) return KeyEventResult.ignored;
    _translate();
    return KeyEventResult.handled;
  }

  /// Desktop: copies the whole translation (Ctrl+C when the text box is not focused, Ctrl+Shift+C anywhere).
  void _copyTranslation() {
    final t = c.result?.translationNatural?.trim() ?? '';
    if (t.isEmpty) return;
    Clipboard.setData(ClipboardData(text: t));
    showCnSnack(context, tr('ترجمه کپی شد', '訳文をコピーしました'));
  }

  Map<ShortcutActivator, VoidCallback> get _desktopKeys => {
    const SingleActivator(LogicalKeyboardKey.enter, control: true): _translate,
    const SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true): _copyTranslation,
    const SingleActivator(LogicalKeyboardKey.keyC, control: true): () {
      if (!_focus.hasFocus) _copyTranslation();
    },
  };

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
    _pageFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text;
    if (t == null || t.isEmpty) {
      if (mounted) showCnSnack(context, tr('کلیپ‌بورد خالی است', 'クリップボードが空です'), icon: Icons.info_outline);
      return;
    }
    Haptics.tap();
    c.setInput(t);
  }

  void _translate() {
    // desktop: keep keyboard focus on the page, so Ctrl+C copies the translation
    isDesktop ? _pageFocus.requestFocus() : _focus.unfocus();
    if (c.input.text.trim().isEmpty) {
      showCnSnack(context, trp('اول متنی بنویسید یا بچسبانید', '先に文を書くか、貼《は》り付けてください'), icon: Icons.edit_note_rounded);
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
        Widget page(Widget child) =>
            isDesktop ? CallbackShortcuts(bindings: _desktopKeys, child: Focus(focusNode: _pageFocus, child: child)) : child;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: page(ListView(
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
                    border: _focus.hasFocus ? CN.primary.withValues(alpha: 0.6) : CN.line,
                    glow: _focus.hasFocus ? CN.primary : null,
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
                            color: CN.text,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.hint ?? trp('متن ژاپنی یا فارسی را اینجا بنویسید یا بچسبانید…', '日本語かペルシア語の文をここに書くか、貼《は》り付けてください…'),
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
                              tooltip: trp('چسباندن', '貼《は》り付け'),
                              onPressed: _paste,
                              icon: Icon(Icons.content_paste_rounded, color: CN.textDim, size: 20),
                            ),
                            IconButton(
                              tooltip: tr('پاک کردن', '消す'),
                              onPressed: text.isEmpty
                                  ? null
                                  : () {
                                      Haptics.tap();
                                      c.clearInput();
                                    },
                              icon: Icon(Icons.backspace_outlined, color: text.isEmpty ? CN.textFaint : CN.textDim, size: 20),
                            ),
                            if (c.result != null)
                              IconButton(
                                tooltip: trp('جابه‌جایی: ترجمه را به‌عنوان ورودی بگذار', '入れ替《か》え：訳文を入力にする'),
                                onPressed: () {
                                  Haptics.light();
                                  c.swap();
                                },
                                icon: Icon(Icons.swap_vert_rounded, color: CN.textDim, size: 22),
                              ),
                            Expanded(
                              child: Text(
                                tr('${faDigits(text.characters.length)} نویسه · ${faDigits(words)} واژه', '${text.characters.length} 文字・${words} 語'),
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: CN.textFaint),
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
                  label: tr('ترجمه کن', '翻訳《ほんやく》する'),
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
                              : tr('${faDigits(DateTime.now().difference(c.startedAt!).inSeconds)} ثانیه'
                                    '${text.length > 1500 ? ' · متن بلند بخش‌به‌بخش ترجمه می‌شود' : ''}', '${DateTime.now().difference(c.startedAt!).inSeconds} 秒${text.length > 1500 ? '・長い文は少しずつ訳します' : ''}'),
                          style: TextStyle(fontSize: 12, color: CN.textFaint),
                        ),
                        TextButton(onPressed: c.cancel, child: Text(tr('لغو', '中止'))),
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
            )),
          ),
        );
      },
    );
  }

  // one line, shrunk to fit: «日本語→ペルシア語» broke in the middle of a word on a 411 dp phone
  Widget _segLabel(String s) => FittedBox(fit: BoxFit.scaleDown, child: Text(s, maxLines: 1, softWrap: false));

  Widget _directionSelector() => SizedBox(
    width: double.infinity,
    child: SegmentedButton<TranslateDirection>(
      key: const Key('direction-selector'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: TranslateDirection.auto, label: _segLabel(tr('خودکار', '自動')), icon: Icon(Icons.auto_awesome_rounded, size: 16)),
        ButtonSegment(value: TranslateDirection.jaFa, label: _segLabel(tr('ژاپنی→فارسی', '日本語→ペルシア語'))),
        ButtonSegment(value: TranslateDirection.faJa, label: _segLabel(tr('فارسی→ژاپنی', 'ペルシア語→日本語'))),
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
                    Icon(Icons.record_voice_over_outlined, size: 18, color: CN.textDim),
                    const SizedBox(width: 8),
                    Expanded(child: Text(tr('لحن ژاپنی', '日本語の話し方'), style: TextStyle(fontSize: 14))),
                    SegmentedButton<String>(
                      key: const Key('register-toggle'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: 'formal', label: Text(tr('رسمی', 'ていねい'))),
                        ButtonSegment(value: 'casual', label: Text(tr('خودمانی', 'くだけた'))),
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
              secondary: Icon(Icons.format_list_numbered_rtl_rounded, size: 18, color: CN.textDim),
              title: Text(tr('ترجمه‌ی تحت‌اللفظی هم بده', '直訳も出す'), style: TextStyle(fontSize: 14)),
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

  TranslationResult? _doneFor;
  int? _doneHistory;
  Widget? _doneWidget;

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
        // the same result keeps the same widget instance, so typing in the box (which rebuilds this page on every
        // keystroke) does not rebuild the whole result view; a theme switch still repaints it (app.dart)
        if (!identical(_doneFor, r) || _doneHistory != c.historyId || _doneWidget == null) {
          _doneFor = r;
          _doneHistory = c.historyId;
          _doneWidget = KeyedSubtree(
            key: ValueKey('done-${c.historyId}-${r.requestId}'),
            child:
                widget.resultBuilder?.call(context, r, c.historyId) ??
                TranslationResultView(result: r, historyId: c.historyId, showOpenDetails: true),
          );
        }
        return _doneWidget!;
      case TranslateState.idle:
        return Padding(
          key: const ValueKey('idle'),
          padding: const EdgeInsets.only(top: 8),
          child: GoldNote(
            title: tr('نکته', 'ヒント'),
            text:
                tr('متن‌های بلند خودکار ترجمه و روماجی‌دار می‌شوند. برای تحلیل واژه‌به‌واژه و جایگزین‌ها، بعد از ترجمه روی هر جمله‌ی ژاپنی بزنید.', '長い文も自動で訳して、ローマ字をつけます。単語ごとの説明や言いかえを見るには、訳したあとで日本語の文をタップしてください。'),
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
      decoration: CN.card(border: CN.accent.withValues(alpha: 0.5), glow: CN.accent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_send_rounded, color: CN.accent)
                  .animate(onPlay: (c) => c.repeat())
                  .rotate(begin: -0.03, end: 0.03, duration: 600.ms, curve: Curves.easeInOut)
                  .then()
                  .rotate(begin: 0.03, end: -0.03, duration: 600.ms).isolated(),
              const SizedBox(width: 10),
              Expanded(
                child: RubyLabel(
                  tr('در صف ترجمه', '翻訳《ほんやく》待ち'),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: CN.accent),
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
                    showCnSnack(context, tr('هنوز به سرور دسترسی نیست', 'まだサーバーにつながりません'), icon: Icons.cloud_off_rounded, color: CN.primary);
                  }
                },
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(tr('بررسی اتصال و ارسال', '接続を確かめて送る')),
              ),
              OutlinedButton(onPressed: () => context.push('/reports'), child: Text(tr('چرا؟', 'なぜ？'))),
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
            border: CN.accent.withValues(alpha: 0.35),
            onTap: () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true, showDragHandle: true, builder: (_) => const QueueSheet()),
            child: Row(
              children: [
                q.isRunning
                    ? CNLoader(size: 14, color: CN.accent)
                    : Icon(Icons.pending_actions_rounded, color: CN.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    [
                      if (n > 0) trp('${faDigits(n)} ترجمه در صف؛ پس از اتصال خودکار ارسال می‌شود', '翻訳《ほんやく》待ち ${n} 件。つながったら自動で送ります'),
                      if (f > 0) tr('${faDigits(f)} مورد ناموفق', '失敗 ${f} 件'),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                Icon(forwardChevron, color: CN.textDim),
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
                  Expanded(
                    child: RubyLabel(tr('صف ترجمه‌ها', '翻訳《ほんやく》待ちの一覧'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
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
                              showCnSnack(context, tr('هنوز به سرور دسترسی نیست', 'まだサーバーにつながりません'), icon: Icons.cloud_off_rounded, color: CN.primary);
                            }
                          },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(tr('ارسال اکنون', '今すぐ送る')),
                  ),
                ],
              ),
              if (q.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr('صف خالی است.', '待っているものはありません。'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: CN.textDim),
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
                          color: it.status == PendingStatus.failed ? CN.primary : CN.accent,
                        ),
                        title: Text(it.request.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                        subtitle: Text(
                          '${faTime(it.createdAt)}${it.lastErrorKind != null ? ' · ${ApiErrorKind.fromCode(it.lastErrorKind).titleFa}' : ''}',
                          style: TextStyle(fontSize: 12, color: CN.textFaint),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: tr('تلاش دوباره', 'もう一度'),
                              onPressed: () => q.retry(it.id),
                              icon: const Icon(Icons.refresh_rounded, size: 20),
                            ),
                            IconButton(
                              tooltip: tr('حذف از صف', '一覧から消す'),
                              onPressed: () {
                                Haptics.tap();
                                q.remove(it.id);
                              },
                              icon: Icon(Icons.delete_outline_rounded, size: 20, color: CN.textDim),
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
