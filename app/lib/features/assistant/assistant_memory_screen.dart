// «حافظه» (Persian side) / 「メモリー」 (Japanese side): what the AI helper remembers about the user across chats.
// The on/off switch, every note (add / edit / delete / delete all), the summary of the current long chat, and a plain
// privacy line: kept only on this phone, sent with a question only while the switch is on. Separate per side.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import 'assistant_memory.dart';
import 'assistant_service.dart';

class _MT {
  const _MT(this.ja);
  final bool ja;
  String get title => ja ? 'メモリー' : 'حافظه';
  String get switchTitle => ja ? 'AIにわたしのことをおぼえてもらう' : 'هوش مصنوعی مرا به خاطر بسپارد';
  String get privacy => ja
      ? 'メモはこの端末《たんまつ》だけに保存《ほぞん》されます。オンのときだけ、質問《しつもん》といっしょにAIに送《おく》られます。オフにすると何《なに》も送られません。'
      : 'یادداشت‌ها فقط روی همین گوشی می‌مانند و فقط وقتی این کلید روشن است همراه سؤال برای هوش مصنوعی فرستاده می‌شوند. خاموش باشد، هیچ چیزی فرستاده نمی‌شود.';
  String get what => ja
      ? 'AIは会話《かいわ》がかわっても、ここにあることをおぼえています：名前《なまえ》、レベル、目標《もくひょう》、好《す》きなこと、よくするまちがい。'
      : 'هوش مصنوعی این‌ها را در همه‌ی گفتگوها یادش می‌ماند: اسمت، سطحت، هدفت، علاقه‌هایت و اشتباه‌هایی که زیاد تکرار می‌کنی.';
  String get examples => ja ? '例《れい》：名前はさくら · ペルシア語は初級《しょきゅう》 · イランを旅行《りょこう》したい · エザーフェをよく忘《わす》れる' : 'مثلاً: اسمم مسعود است · سطحم N5 است · هدفم JLPT N4 است · عاشق انیمه‌ام · «は» و «が» را قاطی می‌کنم';
  String get addHint => ja ? 'おぼえてほしいことを書く…' : 'چیزی که باید یادش بماند…';
  String get add => ja ? '追加' : 'افزودن';
  String get empty => ja ? 'まだメモはありません。AIが「おぼえておく？」と聞いたときにも追加《ついか》できます。' : 'هنوز یادداشتی نیست. وقتی هوش مصنوعی بپرسد «به خاطر بسپارم؟» هم می‌شود اضافه کرد.';
  String get notesTitle => ja ? 'おぼえていること' : 'چیزهایی که یادش هست';
  String get fromAi => ja ? 'AIの提案《ていあん》' : 'پیشنهاد هوش مصنوعی';
  String get edit => ja ? 'なおす' : 'ویرایش';
  String get delete => ja ? '消す' : 'پاک کن';
  String get deleted => ja ? 'メモを消しました' : 'یادداشت پاک شد';
  String get undo => ja ? 'もどす' : 'برگردان';
  String get save => ja ? '保存' : 'ذخیره';
  String get cancel => ja ? 'やめる' : 'نه';
  String get clearAll => ja ? 'メモをすべて消す' : 'پاک کردن همه‌ی یادداشت‌ها';
  String get clearAsk => ja ? 'メモをすべて消しますか？（この端末《たんまつ》から消えます）' : 'همه‌ی یادداشت‌های حافظه از روی این گوشی پاک شود؟';
  String get summaryTitle => ja ? 'この会話《かいわ》のまとめ' : 'خلاصه‌ی همین گفتگو';
  String get summaryInfo => ja
      ? '長《なが》い会話は、古《ふる》い部分《ぶぶん》がAIによって短《みじか》くまとめられ、そのまとめだけが送られます（英語のメモ）。'
      : 'گفتگوی طولانی خودکار خلاصه می‌شود: بخش‌های قدیمی را هوش مصنوعی کوتاه می‌کند و فقط همین خلاصه فرستاده می‌شود (یادداشت انگلیسی).';
  String get summaryNone => ja ? 'まだまとめはありません（会話が長くなると作られます）。' : 'هنوز خلاصه‌ای نیست (وقتی گفتگو طولانی شود ساخته می‌شود).';
  String get summaryClear => ja ? 'まとめを消す' : 'پاک کردن خلاصه';
  String get full => ja ? 'メモは${AiMemory.maxNotes}個まで。いちばん古いものから消えます。' : 'حداکثر ${faDigitsAlways(AiMemory.maxNotes)} یادداشت؛ بیشتر شود، قدیمی‌ترین پاک می‌شود.';
  String get already => ja ? 'もうおぼえています' : 'این را از قبل یادش هست';
}

class AssistantMemoryScreen extends StatefulWidget {
  const AssistantMemoryScreen({super.key, required this.side, this.service});
  final AppSide side;
  final AssistantService? service;
  @override
  State<AssistantMemoryScreen> createState() => _AssistantMemoryScreenState();
}

class _AssistantMemoryScreenState extends State<AssistantMemoryScreen> {
  late final AssistantService _svc = widget.service ?? AssistantService.I;
  AiMemory get _mem => _svc.memory;
  late final _MT t = _MT(widget.side == AppSide.ja);
  final _input = TextEditingController();
  bool get _ja => widget.side == AppSide.ja;

  @override
  void initState() {
    super.initState();
    _mem.addListener(_changed);
    unawaited(_mem.ensureLoaded(widget.side));
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mem.removeListener(_changed);
    _input.dispose();
    super.dispose();
  }

  Widget _txt(String s, {double size = 14, FontWeight w = FontWeight.w400, Color? c, Key? key}) => _ja
      ? RubyLabel(s, key: key, style: JaText.style(size: size, weight: w, color: c ?? CN.text).copyWith(height: 1.5))
      : BidiText(s, key: key, direction: TextDirection.rtl, style: TextStyle(fontSize: size, fontWeight: w, color: c ?? CN.text, height: 1.6));

  Future<void> _add() async {
    final ok = await _mem.add(widget.side, _input.text);
    if (!mounted) return;
    if (ok) {
      _input.clear();
    } else if (_input.text.trim().isNotEmpty) {
      showCnSnack(context, rubyBase(t.already), icon: Icons.info_outline);
    }
  }

  Future<void> _edit(AiMemoryNote n) async {
    final v = await showDialog<String>(context: context, builder: (d) => _EditNoteDialog(text: n.text, t: t));
    if (v != null) await _mem.update(widget.side, n.id, v);
  }

  Future<void> _delete(AiMemoryNote n) async {
    final text = n.text;
    await _mem.remove(widget.side, n.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t.deleted),
        action: SnackBarAction(label: t.undo, onPressed: () => unawaited(_mem.add(widget.side, text, fromAi: n.fromAi))),
      ));
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: _ja ? RubyLabel(t.clearAll) : Text(t.clearAll),
        content: _ja ? RubyLabel(t.clearAsk) : Text(t.clearAsk),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t.cancel)),
          FilledButton(key: const Key('memory-clear-yes'), onPressed: () => Navigator.pop(c, true), child: Text(t.delete)),
        ],
      ),
    );
    if (ok == true) await _mem.clear(widget.side);
  }

  Future<void> _clearSummary() async {
    final s = _svc.session(widget.side);
    setState(() => s.summary = '');
    await _svc.save(widget.side);
  }

  @override
  Widget build(BuildContext context) {
    final on = _mem.enabled(widget.side);
    final notes = _mem.notes(widget.side);
    final summary = _svc.session(widget.side).summary;
    final reduce = CN.reduceMotion(context);
    return Scaffold(
      key: Key(_ja ? 'assistant-memory-ja' : 'assistant-memory-fa'),
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.psychology_alt_rounded, size: 21, color: CN.accentText),
          const SizedBox(width: 8),
          Text(t.title, style: _ja ? JaText.style(size: 19, weight: FontWeight.w800, color: CN.text) : null),
        ]),
      ),
      body: ListView(
        padding: cnPagePadding(context, top: 10),
        children: [
          Material(
            color: CN.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? CN.accent.withValues(alpha: 0.55) : CN.border)),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SwitchListTile(
                key: const Key('memory-switch'),
                value: on,
                onChanged: (v) => _mem.setEnabled(widget.side, v),
                secondary: AnimatedSwitcher(
                  duration: reduce ? Duration.zero : CN.fast,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                  child: Icon(on ? Icons.psychology_alt_rounded : Icons.psychology_outlined, key: ValueKey(on), color: on ? CN.accentText : CN.textDim),
                ),
                title: _txt(t.switchTitle, size: 15, w: FontWeight.w800),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: CN.textDim),
                  const SizedBox(width: 8),
                  Expanded(child: _txt(t.privacy, size: 12.5, c: CN.textDim, key: const Key('memory-privacy'))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          _txt(t.what, size: 13.5),
          const SizedBox(height: 4),
          _txt(t.examples, size: 12, c: CN.textDim),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                key: const Key('memory-add-field'),
                controller: _input,
                maxLength: AiMemory.maxChars,
                minLines: 1,
                maxLines: 3,
                style: _ja ? JaText.style(size: 15, color: CN.text) : const TextStyle(fontSize: 15),
                decoration: InputDecoration(hintText: rubyBase(t.addHint), isDense: true, counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(key: const Key('memory-add'), onPressed: _add, icon: const Icon(Icons.add_rounded, size: 18), label: Text(t.add)),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _txt(t.notesTitle, size: 14, w: FontWeight.w800)),
            if (notes.isNotEmpty) Text(_ja ? '${notes.length}/${AiMemory.maxNotes}' : '${faDigitsAlways(notes.length)}/${faDigitsAlways(AiMemory.maxNotes)}', style: TextStyle(fontSize: 12, color: CN.textDim)),
          ]),
          const SizedBox(height: 6),
          if (notes.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: _txt(t.empty, size: 13, c: CN.textDim, key: const Key('memory-empty'))),
          for (final (i, n) in notes.indexed)
            _FadeIn(
              key: ValueKey('memory-note-${n.id}'),
              delayMs: reduce ? 0 : (i * 40).clamp(0, 400),
              enabled: !reduce,
              child: Padding(
                key: Key('memory-note-$i'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                color: CN.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: CN.border)),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  dense: true,
                  leading: Icon(n.fromAi ? Icons.auto_awesome_rounded : Icons.sticky_note_2_outlined, size: 20, color: n.fromAi ? CN.warning : CN.accentText),
                  title: _txt(n.text, size: 14.5, w: FontWeight.w600),
                  subtitle: n.fromAi ? _txt(t.fromAi, size: 11, c: CN.textDim) : null,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(key: Key('memory-edit-$i'), tooltip: rubyBase(t.edit), icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _edit(n)),
                    IconButton(key: Key('memory-delete-$i'), tooltip: t.delete, icon: const Icon(Icons.delete_outline_rounded, size: 20), onPressed: () => _delete(n)),
                  ]),
                ),
              ),
              ),
            ),
          if (notes.length >= AiMemory.maxNotes) _txt(t.full, size: 12, c: CN.warning),
          if (notes.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(key: const Key('memory-clear-all'), onPressed: _clearAll, icon: const Icon(Icons.delete_sweep_outlined), label: _ja ? RubyLabel(t.clearAll) : Text(t.clearAll)),
            ),
          const SizedBox(height: 14),
          Container(
            key: const Key('memory-summary'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.summarize_outlined, size: 18, color: CN.accentText),
                const SizedBox(width: 8),
                Expanded(child: _txt(t.summaryTitle, size: 14, w: FontWeight.w800)),
              ]),
              const SizedBox(height: 4),
              _txt(t.summaryInfo, size: 12, c: CN.textDim),
              const SizedBox(height: 6),
              if (summary.isEmpty)
                _txt(t.summaryNone, size: 12.5, c: CN.textDim)
              else ...[
                Directionality(textDirection: TextDirection.ltr, child: Text(summary, key: const Key('memory-summary-text'), style: TextStyle(fontSize: 12.5, color: CN.text, height: 1.45))),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(key: const Key('memory-summary-clear'), onPressed: _clearSummary, icon: const Icon(Icons.delete_outline_rounded, size: 18), label: _ja ? RubyLabel(t.summaryClear) : Text(t.summaryClear)),
                ),
              ],
            ]),
          ),
        ],
      ),
    );
  }
}

/// Fades and slides a row in once (after [delayMs]); shown at once when [enabled] is false (reduce motion).
class _FadeIn extends StatefulWidget {
  const _FadeIn({super.key, required this.child, this.delayMs = 0, this.enabled = true});
  final Widget child;
  final int delayMs;
  final bool enabled;
  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 280), value: widget.enabled ? 0 : 1);
  Timer? _t;
  @override
  void initState() {
    super.initState();
    if (widget.enabled) _t = Timer(Duration(milliseconds: widget.delayMs), () => _c.forward());
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(a), child: widget.child));
  }
}

/// Edits one note (owns its text controller, so it lives exactly as long as the dialog).
class _EditNoteDialog extends StatefulWidget {
  const _EditNoteDialog({required this.text, required this.t});
  final String text;
  final _MT t;
  @override
  State<_EditNoteDialog> createState() => _EditNoteDialogState();
}

class _EditNoteDialogState extends State<_EditNoteDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return AlertDialog(
      title: t.ja ? RubyLabel(t.edit) : Text(t.edit),
      content: TextField(key: const Key('memory-edit-field'), controller: _c, autofocus: true, maxLength: AiMemory.maxChars, maxLines: 3, minLines: 1),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.cancel)),
        FilledButton(key: const Key('memory-edit-save'), onPressed: () => Navigator.pop(context, _c.text), child: Text(t.save)),
      ],
    );
  }
}
