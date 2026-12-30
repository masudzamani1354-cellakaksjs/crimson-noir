import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// Settings → advanced: edit the server's model order (GET/PUT /v1/router).
/// Each model can be switched on/off and dragged; the server tries them top to bottom.
class ModelOrderEditor extends StatefulWidget {
  const ModelOrderEditor({super.key});
  @override
  State<ModelOrderEditor> createState() => _ModelOrderEditorState();
}

class _ModelOrderEditorState extends State<ModelOrderEditor> {
  ModelRouterConfig? _cfg;
  Map<String, ProviderStatus> _status = {};
  List<String> _order = [];
  bool _loading = false;
  bool _saving = false;
  bool _dirty = false;
  ApiException? _error;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cfg = await AppServices.I.api.routerConfig();
      Map<String, ProviderStatus> st = {};
      try {
        final h = await AppServices.I.api.health();
        st = {for (final p in h.providers) p.id: p};
      } on ApiException {
        // usage numbers are optional here
      }
      if (!mounted) return;
      setState(() {
        _cfg = cfg;
        _status = st;
        _order = [...cfg.order];
        _dirty = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Enabled models first (in order), then the rest of the catalog.
  List<String> get _rows {
    final cat = _cfg?.catalog.map((m) => m.id).toList() ?? const <String>[];
    return [..._order, ...cat.where((id) => !_order.contains(id))];
  }

  bool get _hasHighQuota => _order.any((id) => !(_cfg?.info(id)?.scarce ?? false));

  void _toggle(String id, bool on) {
    Haptics.tap();
    setState(() {
      if (on) {
        _order.add(id);
      } else {
        _order.remove(id);
      }
      _dirty = true;
    });
  }

  void _reorder(int oldIndex, int newIndex) {
    // only enabled rows (the first _order.length) can be reordered
    if (oldIndex >= _order.length) return;
    // onReorderItem: newIndex is already where the row lands (the removed row is accounted for)
    newIndex = newIndex.clamp(0, _order.length - 1);
    Haptics.light();
    setState(() {
      final id = _order.removeAt(oldIndex);
      _order.insert(newIndex, id);
      _dirty = true;
    });
  }

  Future<void> _save({bool reset = false}) async {
    if (!reset && !_hasHighQuota) {
      showCnSnack(context, tr('دست‌کم یک مدل پرسهمیه (مثل 3.1 Flash-Lite) باید روشن بماند', '回数の多いモデル（3.1 Flash-Lite など）を少なくとも一つオンにしておいてください'), icon: Icons.error_outline, color: CN.primary);
      return;
    }
    setState(() => _saving = true);
    try {
      final cfg = await AppServices.I.api.setRouterOrder(reset ? null : _order);
      if (!mounted) return;
      setState(() {
        _cfg = cfg;
        _order = [...cfg.order];
        _dirty = false;
      });
      showCnSnack(context, reset ? tr('ترتیب پیش‌فرض برگشت', 'もとの順番にもどしました') : tr('ترتیب مدل‌ها روی سرور ذخیره شد', 'モデルの順番をサーバーに保存しました'));
    } on ApiException catch (e) {
      if (mounted) showCnSnack(context, '${e.kind.titleFa}: ${e.displayFa}', icon: Icons.error_outline, color: CN.primary);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _cfg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RubyLabel(
          tr('سرور مدل‌ها را از بالا به پایین امتحان می‌کند؛ اگر مدلی سهمیه‌اش تمام شد یا شلوغ بود، سراغ بعدی می‌رود. '
          'مدل‌های «کم‌سهمیه» فقط حدود ۲۰ ترجمه در روز دارند و فعلاً خیلی کندند (۵۰ تا ۹۰ ثانیه)، برای همین پیش‌فرض خاموش‌اند.', 'サーバーはモデルを上から順に試します。回数の上限に来たり混んでいたりすると、次のモデルに進みます。「回数が少ない」モデルは1日 約20回しか使えず、今はとても遅《おそ》い（50〜90秒）ので、最初はオフです。'),
          style: TextStyle(fontSize: 12.5, color: CN.textDim, height: 1.7),
        ),
        const SizedBox(height: 10),
        if (cfg == null && !_loading && _error == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('router-load'),
              onPressed: _load,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(tr('دریافت ترتیب فعلی از سرور', '今の順番をサーバーから取っています')),
            ),
          ),
        if (_loading) const SkeletonCard(lines: 3, title: false),
        if (_error != null) ...[
          WarnNote(text: '${_error!.kind.titleFa}: ${_error!.displayFixFa}'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: _load, child: Text(tr('دوباره', 'もう一度'))),
          ),
        ],
        if (cfg != null && !_loading) ...[
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: _reorder,
            children: [
              for (final (i, id) in _rows.indexed) _row(cfg, id, i),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const Key('router-save'),
                  onPressed: (_saving || !_dirty) ? null : () => _save(),
                  icon: _saving
                      ? const CNLoader(size: 12)
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(tr('ذخیره روی سرور', 'サーバーに保存')),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: _saving ? null : () => _save(reset: true),
                child: Text(tr('پیش‌فرض', 'もとにもどす')),
              ),
            ],
          ),
          if (cfg.custom && !_dirty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('ترتیب سفارشی فعال است.', '自分で決めた順番を使っています。'), style: TextStyle(fontSize: 11.5, color: CN.accent)),
            ),
        ],
      ],
    );
  }

  Widget _row(ModelRouterConfig cfg, String id, int i) {
    final info = cfg.info(id);
    final enabled = _order.contains(id);
    final st = _status[id];
    final label = info?.labelFa ?? modelLabelFa(id);
    final limit = info?.estLimit;
    final sub = <String>[
      if (st != null) tr('امروز ${st.quota.usageFa}', '今日 ${st.quota.usageFa}') else if (limit != null) tr('سقف روزانه حدود ${faDigits(limit)}', '1日の上限 約 $limit'),
      if (info?.scarce ?? false) trp('کم‌سهمیه و کند', '回数が少なく遅《おそ》い'),
    ].join(' · ');
    return Container(
      key: ValueKey('router-row-$id'),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: enabled ? CN.primary.withValues(alpha: 0.06) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (enabled ? CN.primary : CN.textFaint).withValues(alpha: 0.25)),
      ),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 8),
        leading: enabled
            ? ReorderableDragStartListener(
                index: i,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.drag_indicator_rounded, color: CN.textFaint, size: 20),
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: CN.primary.withValues(alpha: 0.15),
                      child: Text(faDigits(i + 1), style: TextStyle(color: CN.primaryText, fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Icon(Icons.remove_circle_outline_rounded, color: CN.textFaint, size: 20),
              ),
        title: Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: enabled ? CN.text : CN.textDim)),
        subtitle: sub.isEmpty ? null : Text(sub, style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
        trailing: Switch(
          key: Key('router-switch-$id'),
          value: enabled,
          onChanged: (v) => _toggle(id, v),
        ),
      ),
    );
  }
}
