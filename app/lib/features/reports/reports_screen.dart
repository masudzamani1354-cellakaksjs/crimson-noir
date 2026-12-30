import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../core/api/api_errors.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/server_banner.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';
import '../settings/side_picker.dart' show SideSettingsTile;

enum Overall { ok, degraded, down, unknown }

enum StepState { ok, fail, unknown }

/// Runs the live checks for the Reports screen: device → server (/v1/ping) → AI (/v1/health).
class ReportsController extends ChangeNotifier {
  bool running = false;
  Overall overall = Overall.unknown;
  ApiException? mainError;
  PingResult? ping;
  HealthReport? health;
  List<ErrorEvent> errors = const [];
  DateTime? checkedAt;
  StepState device = StepState.unknown, server = StepState.unknown, ai = StepState.unknown;

  Future<void> run() async {
    if (running) return;
    final svc = AppServices.I;
    running = true;
    mainError = null;
    notifyListeners();
    try {
      device = svc.connectivity.deviceOnline ? StepState.ok : StepState.fail;
      server = StepState.unknown;
      ai = StepState.unknown;
      ping = null;
      health = null;
      if (device == StepState.fail) {
        overall = Overall.down;
        mainError = ApiException(ApiErrorKind.offline);
        return;
      }
      try {
        ping = await svc.api.ping();
        server = ping!.ok ? StepState.ok : StepState.fail;
        if (ping!.ok) svc.connectivity.reportServerVersion(ping!.version);
        svc.connectivity.reportSuccess();
      } on ApiException catch (e) {
        server = StepState.fail;
        overall = Overall.down;
        mainError = e;
        return;
      }
      try {
        health = await svc.api.health();
        final h = health!;
        overall = switch (h.overall) {
          'ok' => Overall.ok,
          'degraded' => Overall.degraded,
          _ => Overall.down,
        };
        ai = overall == Overall.down ? StepState.fail : StepState.ok;
        if (overall != Overall.ok) {
          final firstErr = h.providers.where((p) => p.error != null).map((p) => p.error!).firstOrNull;
          if (firstErr != null) {
            mainError = ApiException(
              ApiErrorKind.fromCode(firstErr.kind),
              httpStatus: firstErr.httpStatus,
              messageFa: firstErr.messageFa,
              messageRaw: firstErr.messageRaw,
            );
          }
        }
      } on ApiException catch (e) {
        ai = StepState.fail;
        overall = Overall.down;
        mainError = e;
      }
    } finally {
      final local = await svc.db.recentErrors(limit: 30);
      final merged = [...?health?.lastErrors, ...local]..sort((a, b) => b.time.compareTo(a.time));
      errors = merged.take(40).toList();
      checkedAt = DateTime.now();
      running = false;
      notifyListeners();
    }
  }
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _c = ReportsController();

  @override
  void initState() {
    super.initState();
    _c.run();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    Haptics.medium();
    await _c.run();
    if (!mounted) return;
    Haptics.light();
    showCnSnack(
      context,
      switch (_c.overall) {
        Overall.ok => tr('همه‌چیز سالم است', 'すべて正常です'),
        Overall.degraded => tr('کار می‌کند ولی با اختلال', '動いていますが、不調があります'),
        _ => tr('مشکل پیدا شد؛ علت در بالا آمده است', '問題が見つかりました。原因は上にあります'),
      },
      icon: _c.overall == Overall.ok ? Icons.check_circle_outline : Icons.error_outline,
      color: _c.overall == Overall.ok ? CN.accent : CN.primary,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('گزارش وضعیت', '状態レポート')), actions: const [NetIndicator(compact: true)]),
      body: ListenableBuilder(
        listenable: _c,
        builder: (context, _) {
          var i = 0;
          return RefreshIndicator(
            color: CN.primary,
            onRefresh: _c.run,
            child: ListView(
              padding: cnPagePadding(context, top: 8),
              children: [
                const ServerVersionBanner(),
                _StatusOrb(overall: _c.overall, running: _c.running).stagger(i++),
                const SizedBox(height: 10),
                Center(
                  child: Text(
                    _c.checkedAt == null ? tr('در حال بررسی…', '確認中…') : tr('آخرین بررسی: ${faTime(_c.checkedAt!)}', '最後の確認：${jaClock(_c.checkedAt!)}'),
                    style: TextStyle(fontSize: 12, color: CN.textFaint),
                  ),
                ),
                const SizedBox(height: 16),
                _Chain(c: _c).stagger(i++),
                const SizedBox(height: 14),
                if (_c.mainError != null) ...[_ReasonCard(error: _c.mainError!).stagger(i++), const SizedBox(height: 14)],
                FilledButton.icon(
                  key: const Key('test-now'),
                  onPressed: _c.running ? null : _test,
                  icon: _c.running
                      ? CNLoader(size: 14, color: CN.text)
                      : const Icon(Icons.bolt_rounded),
                  label: Text(_c.running ? tr('در حال آزمایش…', 'テスト中…') : tr('آزمایش اکنون', '今テストする')),
                ).stagger(i++),
                const SizedBox(height: 16),
                // «زبان من / わたしの言葉»: the side can also be changed from here (user request, item 69) — the same
                // picker as Settings, so the two sides stay separate everywhere else
                Material(
                  key: const Key('reports-side'),
                  color: CN.surface,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: CN.line)),
                  child: const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: SideSettingsTile()),
                ).stagger(i++),
                const SizedBox(height: 20),
                if (_c.health != null) ...[
                  _QuotaCard(h: _c.health!).stagger(i++),
                  const SizedBox(height: 14),
                  _sectionTitle(tr('وضعیت هر مدل (به ترتیب مسیریابی)', 'モデルごとの状態（使う順）')),
                  for (final p in _c.health!.providers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ProviderCard(p: p).stagger(i++),
                    ),
                  const SizedBox(height: 6),
                ],
                _sectionTitle(tr('صدا', '声')),
                VoiceReportCard(server: _c.health?.voice ?? const {}, local: VoiceService.maybe?.prefs.countsToday ?? const {}).stagger(i++),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _sectionTitle(tr('آخرین خطاها', '最近のエラー'))),
                    Flexible(
                      child: TextButton(
                        key: const Key('clear-errors'),
                        onPressed: () async {
                          await AppServices.I.db.clearErrors();
                          await _c.run();
                        },
                        child: Text(tr('پاک کردن خطاهای برنامه', 'アプリのエラーを消す'), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
                if (_c.errors.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      tr('خطایی ثبت نشده است.', 'エラーは記録されていません。'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CN.textDim),
                    ),
                  ),
                for (final e in _c.errors) _ErrorTile(e: e),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
  );
}

class _StatusOrb extends StatelessWidget {
  const _StatusOrb({required this.overall, required this.running});
  final Overall overall;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final (color, icon, title, sub) = running && overall == Overall.unknown
        ? (CN.textDim, Icons.sync_rounded, tr('در حال بررسی', '確認中'), tr('اتصال، سرور و مدل‌ها', '接続・サーバー・モデル'))
        : switch (overall) {
            Overall.ok => (CN.accent, Icons.check_rounded, tr('هوش مصنوعی کار می‌کند', 'AIは動いています'), tr('همه‌ی مسیرها سالم‌اند', 'すべての経路が正常です')),
            Overall.degraded => (CN.accent, Icons.priority_high_rounded, tr('کار می‌کند، با اختلال', '動いていますが、不調があります'), tr('برخی مدل‌ها در دسترس نیستند', '使えないモデルがあります')),
            Overall.down => (CN.primary, Icons.close_rounded, tr('از کار افتاده', '止まっています'), tr('علت اصلی در زیر آمده است', '主な原因は下にあります')),
            Overall.unknown => (CN.textDim, Icons.help_outline_rounded, tr('نامشخص', '不明'), ''),
          };
    return Column(
      children: [
        SizedBox(
          width: 170,
          height: 170,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var k = 0; k < 2; k++)
                Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
                      ),
                    )
                    .animate(onPlay: (c) => running ? c.repeat() : loopFew(c), delay: (k * 900).ms)
                    .scaleXY(begin: 0.7, end: 1.15, duration: 1800.ms, curve: Curves.easeOut)
                    .fadeOut(duration: 1800.ms).isolated(),
              AnimatedContainer(
                duration: CN.slow,
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0.12)]),
                  border: Border.all(color: color, width: 2),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 40, spreadRadius: 2)],
                ),
                child: running
                    ? Icon(Icons.sync_rounded, size: 52, color: CN.text).animate(onPlay: (c) => c.repeat()).rotate(duration: 1200.ms).isolated()
                    : Icon(
                        icon,
                        size: 58,
                        color: CN.text,
                      ).animate(key: ValueKey(overall)).scale(curve: Curves.elasticOut, duration: 700.ms),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        AnimatedSwitcher(
          duration: CN.medium,
          child: Text(
            title,
            key: ValueKey(title),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
          ),
        ),
        if (sub.isNotEmpty) Text(sub, style: TextStyle(color: CN.textDim)),
      ],
    );
  }
}

class _Chain extends StatelessWidget {
  const _Chain({required this.c});
  final ReportsController c;
  @override
  Widget build(BuildContext context) {
    Widget step(String label, IconData icon, StepState s, String? detail) {
      final color = switch (s) {
        StepState.ok => CN.accent,
        StepState.fail => CN.primary,
        StepState.unknown => CN.textFaint,
      };
      return Expanded(
        child: Column(
          children: [
            AnimatedContainer(
              duration: CN.medium,
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.14),
                border: Border.all(color: color),
              ),
              child: Icon(s == StepState.fail ? Icons.close_rounded : icon, color: color, size: 22),
            ),
            const SizedBox(height: 6),
            RubyLabel(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            if (detail != null) Text(detail, style: TextStyle(fontSize: 11, color: CN.textFaint)),
          ],
        ),
      );
    }

    Widget link(StepState a) => Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: SizedBox(width: 24, child: Divider(color: a == StepState.ok ? CN.accent : CN.textFaint, thickness: 2)),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: CN.card(),
      child: Row(
        children: [
          step(tr('دستگاه', '端末《たんまつ》'), Icons.smartphone_rounded, c.device, c.device == StepState.fail ? tr('آفلاین', 'オフライン') : null),
          link(c.device),
          step(tr('سرور', 'サーバー'), Icons.dns_rounded, c.server, c.ping?.latencyMs != null ? '${faDigits(c.ping!.latencyMs!)} ms${c.ping!.version != null ? ' · v${c.ping!.version}' : ''}' : null),
          link(c.server),
          step('Gemini', Icons.auto_awesome_rounded, c.ai, null),
        ],
      ),
    );
  }
}

class _ReasonCard extends StatelessWidget {
  const _ReasonCard({required this.error});
  final ApiException error;
  @override
  Widget build(BuildContext context) {
    final k = error.kind;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(border: CN.primary.withValues(alpha: 0.5), glow: CN.primary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('علت اصلی', '主な原因'), style: TextStyle(fontSize: 12, color: CN.textFaint)),
          const SizedBox(height: 2),
          Text(
            k.titleFa,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.primaryText),
          ),
          const SizedBox(height: 6),
          Text(error.displayFa, style: const TextStyle(height: 1.8)),
          const SizedBox(height: 8),
          GoldNote(title: tr('راه‌حل', '直し方'), text: error.displayFixFa, icon: Icons.build_circle_outlined),
          if (k == ApiErrorKind.unauthorized || k == ApiErrorKind.noKey || k == ApiErrorKind.notConfigured || k == ApiErrorKind.invalidKey)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => context.push('/settings'),
                icon: const Icon(Icons.settings_outlined, size: 18),
                label: Text(tr('رفتن به تنظیمات', '設定へ')),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuotaCard extends StatelessWidget {
  const _QuotaCard({required this.h});
  final HealthReport h;
  @override
  Widget build(BuildContext context) {
    final used = h.providers.fold<int>(0, (a, p) => a + p.quota.usedToday);
    final limits = h.providers.map((p) => p.quota.estLimit).whereType<int>().toList();
    final limit = limits.isEmpty ? null : limits.fold<int>(0, (a, b) => a + b);
    final frac = limit == null || limit == 0 ? null : (used / limit).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: CN.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.data_usage_rounded, color: CN.accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('مصرف امروز', '今日の使用量'), style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              Text(
                limit == null ? tr('${faDigits(used)} درخواست', '$used 回') : tr('${faDigits(used)} از ~${faDigits(limit)}', '$used / 約 $limit'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (frac != null) ...[const SizedBox(height: 10), _AnimatedBar(value: frac, color: frac > 0.85 ? CN.primary : CN.accent)],
          if (h.providers.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              key: const Key('per-model-usage'),
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in h.providers)
                  TagChip(
                    '${p.labelFa}  ${p.quota.usageFa}',
                    color: (p.quota.estLimit != null && p.quota.usedToday >= p.quota.estLimit!) ? CN.primary : (p.scarce ? CN.accent : null),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(
            tr('روز سهمیه با نیمه‌شب آمریکا (حدود ۱۱:۳۰ صبح تهران) عوض می‌شود. «حد» تخمینی است.', '回数の上限はアメリカの真夜中（日本時間で午後5時ごろ）に新しくなります。「上限」は目安です。'),
            style: TextStyle(fontSize: 11.5, color: CN.textFaint),
          ),
        ],
      ),
    );
  }
}

class _AnimatedBar extends StatelessWidget {
  const _AnimatedBar({required this.value, required this.color});
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) => ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: CNProgress(value: v, minHeight: 8, color: color, backgroundColor: CN.bg),
    ),
  );
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({required this.p});
  final ProviderStatus p;
  @override
  Widget build(BuildContext context) {
    final color = p.ok ? CN.accent : CN.primary;
    final err = p.error;
    final kind = err == null ? null : ApiErrorKind.fromCode(err.kind);
    final limit = p.quota.estLimit;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CN.card(border: color.withValues(alpha: 0.3)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [BoxShadow(color: color, blurRadius: 6)],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.labelFa, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (p.labelFa != p.model)
                      Text(p.model, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 10.5, color: CN.textFaint)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TagChip(p.ok ? tr('سالم', '正常') : (kind?.titleFa ?? tr('خطا', 'エラー')), color: color),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (p.latencyMs != null) Text(tr('تأخیر: ${faDigits(p.latencyMs!)} ms', '応答時間：${p.latencyMs!} ms'), style: TextStyle(fontSize: 12, color: CN.textDim)),
              const Spacer(),
              Text(
                tr('امروز: ${p.quota.usageFa}', '今日：${p.quota.usageFa}'),
                style: TextStyle(fontSize: 12, color: CN.textDim),
              ),
            ],
          ),
          if (p.scarce && !p.probed && p.error == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr('سهمیه‌ی این مدل کم است (حدود ${faDigits(limit ?? 20)} در روز)؛ برای هدر نرفتن، زنده آزمایش نمی‌شود.', 'このモデルは回数が少ないので（1日 約 ${limit ?? 20} 回）、むだにしないよう実際のテストはしません。'),
                style: TextStyle(fontSize: 11.5, color: CN.textFaint),
              ),
            ),
          if (limit != null && limit > 0) ...[
            const SizedBox(height: 6),
            _AnimatedBar(value: math.min(1, p.quota.usedToday / limit), color: color),
          ],
          if (err != null) ...[
            const SizedBox(height: 8),
            Text(err.messageFa ?? kind!.reasonFa, style: const TextStyle(fontSize: 13)),
            if (kind != null && kind.fixFa.isNotEmpty)
              Text(kind.fixFa, style: TextStyle(fontSize: 12, color: CN.accent.withValues(alpha: 0.9))),
          ],
        ],
      ),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  const _ErrorTile({required this.e});
  final ErrorEvent e;
  @override
  Widget build(BuildContext context) {
    final k = ApiErrorKind.fromCode(e.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: CN.card(radius: 16),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            shape: const RoundedRectangleBorder(),
            collapsedShape: const RoundedRectangleBorder(),
            iconColor: CN.primary,
            collapsedIconColor: CN.textDim,
            leading: Icon(e.source == 'server' ? Icons.dns_outlined : Icons.smartphone_outlined, color: CN.primary, size: 20),
            title: Text(k.titleFa, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(
              [
                faTime(e.time),
                e.source == 'server' ? tr('سرور', 'サーバー') : tr('برنامه', 'アプリ'),
                ?e.model,
                if (e.httpStatus != null) 'HTTP ${e.httpStatus}',
              ].join(' · '),
              style: TextStyle(fontSize: 11.5, color: CN.textFaint),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(k.reasonFa, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 4),
              if (k.fixFa.isNotEmpty) Text(tr('راه‌حل: ${k.fixFa}', '直し方：${k.fixFa}'), style: TextStyle(fontSize: 12.5, color: CN.accent.withValues(alpha: 0.9))),
              if (e.message != null && e.message!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  e.message!,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 11, color: CN.textFaint),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


/// Reports → صدا: what spoke today on this phone (bundled clips, VOICEVOX, Gemini, phone voice, fallbacks),
/// how speech input reached the server (phone recognizer vs the optional Gemini audio fallback), and the
/// online TTS engines' state from /v1/health.
class VoiceReportCard extends StatelessWidget {
  const VoiceReportCard({super.key, required this.server, required this.local});
  final Map<String, dynamic> server;
  final Map<String, int> local;

  @override
  Widget build(BuildContext context) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    final stt = (server['stt_today'] as Map?)?.cast<String, dynamic>() ?? const {};
    final engines = ((server['engines'] as List?) ?? const []).whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
    final played = <(String, int)>[
      (tr('کلیپ آماده', '録音ずみ'), local['clip'] ?? 0),
      (trp('VOICEVOX روی گوشی', '端末《たんまつ》の VOICEVOX'), local['voicevox'] ?? 0),
      (tr('Gemini آنلاین', 'Gemini オンライン'), local['gemini'] ?? 0),
      (trp('صدای گوشی', '端末《たんまつ》の声'), local['phone'] ?? 0),
      (tr('صدای جایگزین', '代わりの声'), local['fallback'] ?? 0),
    ];
    return Container(
      key: const Key('voice-report'),
      padding: const EdgeInsets.all(16),
      decoration: CN.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.graphic_eq_rounded, color: CN.accent, size: 20),
            SizedBox(width: 8),
            Expanded(child: Text(tr('صدا و گفتار امروز', '今日の声と音声認識'), style: TextStyle(fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final (l, c) in played) TagChip(tr('$l  ${faDigits(c)}', '$l  $c'))]),
          const SizedBox(height: 12),
          Text(tr('ورودی صوتی در «مکالمه»', '「会話」の音声入力'), style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            TagChip(tr('تشخیص گفتار گوشی  ${faDigits(n(stt['device']) > 0 ? n(stt['device']) : (local['stt_device'] ?? 0))}', '端末《たんまつ》の音声認識  ${n(stt['device']) > 0 ? n(stt['device']) : (local['stt_device'] ?? 0)}'), color: CN.accent),
            TagChip(tr('Gemini (پشتیبان)  ${faDigits(n(stt['gemini']) > 0 ? n(stt['gemini']) : (local['stt_gemini'] ?? 0))}', 'Gemini（予備）  ${n(stt['gemini']) > 0 ? n(stt['gemini']) : (local['stt_gemini'] ?? 0)}')),
            TagChip(tr('نوشتاری  ${faDigits(n(stt['typed']))}', '文字入力  ${n(stt['typed'])}')),
          ]),
          const SizedBox(height: 6),
          RubyLabel(tr('صدا روی خود گوشی به متن تبدیل می‌شود و فقط متن برای ترجمه می‌رود؛ هر پیام یک درخواست ترجمه حساب می‌شود.', '声は端末《たんまつ》の中で文字にして、文字だけを翻訳《ほんやく》に送ります。メッセージ1通が翻訳《ほんやく》1回分です。'),
              style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          if (engines.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('صداهای آنلاین Gemini', 'Gemini のオンラインの声'), style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final e in engines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  Icon(e['quota_exhausted'] == true ? Icons.block_rounded : Icons.check_circle_outline_rounded,
                      size: 16, color: e['quota_exhausted'] == true ? CN.primary : CN.accent),
                  const SizedBox(width: 6),
                  Expanded(child: Text('${e['model']}', textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12.5))),
                  Text(tr('${faDigits(n(e['ok_today']))} موفق · ${faDigits(n(e['errors_today']))} خطا', '成功 ${n(e['ok_today'])}・エラー ${n(e['errors_today'])}'), style: const TextStyle(fontSize: 12)),
                ]),
              ),
            Text(tr('درخواست صدا: ${faDigits(n(server['tts_requests_today']))} · مکالمه: ${faDigits(n(server['converse_requests_today']))}', '声のリクエスト：${n(server['tts_requests_today'])}・会話：${n(server['converse_requests_today'])}'),
                style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          ],
          if (server['note_fa'] is String) ...[
            const SizedBox(height: 6),
            Text(server['note_fa'] as String, style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
          ],
        ],
      ),
    );
  }
}
