import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/api/api_errors.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/server_banner.dart';
import '../../core/widgets/ja_text.dart';
import '../translator/translator_screen.dart' show QueueSheet;
import 'model_order_editor.dart';
import '../../core/platform/desktop.dart';
import '../../core/mode/app_side.dart';
import 'side_picker.dart';

const appVersion = '1.0.0';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final s = AppServices.I.settings;
  late final _url = TextEditingController(text: s.baseUrl);
  late final _token = TextEditingController(text: s.token ?? '');
  bool _showToken = false;
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  String? _validateUrl(String u) {
    final t = u.trim();
    if (t.isEmpty) return 'نشانی خالی است';
    final uri = Uri.tryParse(t);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
      return 'نشانی باید با https:// شروع شود، مثل https://crimson-noir-api.example.workers.dev';
    }
    return null;
  }

  Future<void> _saveUrl() async {
    final err = _validateUrl(_url.text);
    if (err != null) {
      showCnSnack(context, err, icon: Icons.error_outline, color: CN.primary);
      return;
    }
    Haptics.light();
    await s.setBaseUrl(_url.text);
    _url.text = s.baseUrl;
    if (mounted) showCnSnack(context, 'نشانی سرور ذخیره شد');
  }

  Future<void> _saveToken() async {
    Haptics.light();
    await s.setToken(_token.text);
    if (mounted) {
      showCnSnack(context, _token.text.trim().isEmpty ? 'توکن حذف شد' : 'توکن در حافظه‌ی امن ذخیره شد', icon: Icons.lock_outline);
    }
  }

  Future<void> _test() async {
    if (s.baseUrl.isEmpty) {
      showCnSnack(context, 'اول نشانی سرور را ذخیره کنید', icon: Icons.info_outline);
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    Haptics.tap();
    try {
      final p = await AppServices.I.api.ping();
      String msg = 'سرور پاسخ داد (${faDigits(p.latencyMs ?? 0)} ms، نسخه ${p.version ?? '?'}).';
      var ok = true;
      try {
        final h = await AppServices.I.api.health();
        msg += h.overall == 'ok' ? ' توکن درست است و هوش مصنوعی آماده است.' : ' توکن درست است؛ وضعیت مدل‌ها: ${h.overall}.';
      } on ApiException catch (e) {
        ok = false;
        msg += ' اما: ${e.kind.titleFa} — ${e.displayFixFa}';
      }
      _testOk = ok;
      _testResult = msg;
    } on ApiException catch (e) {
      _testOk = false;
      _testResult = '${e.kind.titleFa}: ${e.displayFa}\n${e.displayFixFa}';
    } finally {
      if (mounted) {
        setState(() => _testing = false);
        _testOk ? Haptics.light() : Haptics.heavy();
      }
    }
  }

  Future<void> _openSetup() async {
    if (s.baseUrl.isEmpty) {
      final err = _validateUrl(_url.text);
      if (err != null) {
        showCnSnack(context, 'اول نشانی سرور را وارد و ذخیره کنید', icon: Icons.info_outline);
        return;
      }
      await s.setBaseUrl(_url.text);
    }
    if (!mounted) return;
    final token = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _SetupSheet(),
    );
    if (token != null && mounted) {
      _token.text = token;
      setState(() {});
      showCnSnack(context, 'راه‌اندازی کامل شد؛ توکن ذخیره شد', icon: Icons.verified_rounded);
    }
  }

  Future<void> _confirm(String title, String body, Future<void> Function() action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('انصراف', 'キャンセル'), style: TextStyle(color: CN.textDim)),
          ),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('تأیید', 'OK'))),
        ],
      ),
    );
    if (ok == true) {
      Haptics.medium();
      await action();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    var i = 0;
    return Scaffold(
      appBar: AppBar(title: Text(tr('تنظیمات', '設定')), actions: [NetIndicator(compact: true)]),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            const ServerVersionBanner(),
            // «زبان من / わたしの言葉»: the ONLY switch between the two sides (besides the first-run picker)
            _Section(title: tr('زبان من', 'わたしの言葉'), icon: Icons.translate_rounded, children: const [SideSettingsTile()]),
            _Section(
              title: tr('ظاهر و تم', '見た目とテーマ'),
              icon: Icons.palette_rounded,
              children: [
                ListTile(
                  key: const Key('open-appearance'),
                  contentPadding: EdgeInsets.zero,
                  leading: Row(
                    mainAxisSize: MainAxisSize.min,
                    textDirection: TextDirection.ltr,
                    children: [
                      for (final c in [CN.primary, CN.secondary, CN.accent])
                        Container(width: 14, height: 14, margin: const EdgeInsets.only(right: 3), decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: CN.line))),
                    ],
                  ),
                  title: Text(CN.palette.name, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(CN.isDark ? tr('حالت تاریک', 'ダークモード') : tr('حالت روشن', 'ライトモード'), style: TextStyle(fontSize: 12, color: CN.textDim)),
                  trailing: Icon(Icons.chevron_left_rounded, color: CN.textDim),
                  onTap: () => context.push('/appearance'),
                ),
              ],
            ).stagger(i++),
            _Section(
              title: tr('اتصال به سرور', 'サーバー接続'),
              icon: Icons.dns_rounded,
              children: [
                TextField(
                  key: const Key('base-url'),
                  controller: _url,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: tr('نشانی سرور (Worker)', 'サーバーのアドレス (Worker)'),
                    hintText: 'https://crimson-noir-api.xxx.workers.dev',
                    suffixIcon: IconButton(
                      tooltip: tr('ذخیره', '保存'),
                      onPressed: _saveUrl,
                      icon: Icon(Icons.save_outlined, color: CN.primary),
                    ),
                  ),
                  onSubmitted: (_) => _saveUrl(),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('token'),
                  controller: _token,
                  obscureText: !_showToken,
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: tr('توکن دسترسی', 'アクセストークン'),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: _showToken ? tr('پنهان', '非表示') : tr('نمایش', '表示'),
                          onPressed: () => setState(() => _showToken = !_showToken),
                          icon: Icon(_showToken ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: CN.textDim),
                        ),
                        IconButton(
                          tooltip: tr('ذخیره', '保存'),
                          onPressed: _saveToken,
                          icon: Icon(Icons.save_outlined, color: CN.primary),
                        ),
                      ],
                    ),
                  ),
                  onSubmitted: (_) => _saveToken(),
                ),
                const SizedBox(height: 6),
                Text(
                    switch (hostOs) {
                      'android' => 'توکن در حافظه‌ی امن گوشی (Keystore) نگه داشته می‌شود.',
                      'windows' => 'توکن در حافظه‌ی امن ویندوز، فقط برای همین کاربر، نگه داشته می‌شود.',
                      'linux' => 'توکن در کیف کلید سیستم (Secret Service) نگه داشته می‌شود؛ اگر نباشد، در فایلی که فقط همین کاربر می‌خواند.',
                      _ => 'توکن روی همین دستگاه نگه داشته می‌شود.',
                    },
                    style: TextStyle(fontSize: 11.5, color: CN.textFaint)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _testing ? null : _test,
                        icon: _testing
                            ? const CNLoader(size: 12)
                            : const Icon(Icons.network_check_rounded, size: 18),
                        label: Text(tr('آزمایش اتصال', '接続テスト')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _openSetup,
                        icon: const Icon(Icons.key_rounded, size: 18),
                        label: Text(tr('راه‌اندازی یک‌باره', 'かんたん初期設定')),
                      ),
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: CN.medium,
                  child: _testResult == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: _testOk ? GoldNote(text: _testResult!, icon: Icons.check_circle_outline) : WarnNote(text: _testResult!),
                        ),
                ),
              ],
            ).stagger(i++),
            _Section(
              title: tr('پیشرفته', 'くわしい設定'),
              icon: Icons.tune_rounded,
              children: [
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    key: const Key('advanced-models'),
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 4),
                    leading: Icon(Icons.alt_route_rounded, color: CN.accent),
                    title: Text(tr('ترتیب مدل‌های ترجمه (روی سرور)', '翻訳モデルの順番（サーバー）'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    children: const [ModelOrderEditor()],
                  ),
                ),
              ],
            ).stagger(i++),
            _Section(
              title: tr('حس و حال', '雰囲気'),
              icon: Icons.auto_awesome_outlined,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('لرزش لمسی', 'タップの振動')),
                  value: s.haptics,
                  onChanged: (v) {
                    s.setHaptics(v);
                    if (v) Haptics.light();
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('پس‌زمینه‌ی متحرک صفحه‌ی خانه', 'ホームの動く背景')),
                  subtitle: Text(tr('خاموش کردن، باتری کمتری مصرف می‌کند', 'オフにすると電池が長持ちします'), style: TextStyle(fontSize: 12, color: CN.textFaint)),
                  value: s.richMotion,
                  onChanged: s.setRichMotion,
                ),
              ],
            ).stagger(i++),
            _Section(
              title: tr('واژه‌نامه', '辞書'),
              icon: Icons.menu_book_rounded,
              children: [
                SwitchListTile(
                  key: const Key('dict-show-english'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('نمایش معنی انگلیسی کنار فارسی', '英語の意味もいっしょに表示')),
                  subtitle: Text(
                    'معنی فارسی واژه‌ها ترجمه‌ی ماشینیِ معنی‌های انگلیسی JMdict است؛ واژه‌ای که هنوز فارسی ندارد همیشه انگلیسی نشان داده می‌شود.',
                    style: TextStyle(fontSize: 12, color: CN.textFaint),
                  ),
                  value: s.dictShowEnglish,
                  onChanged: s.setDictShowEnglish,
                ),
              ],
            ).stagger(i++),
            _Section(
              title: tr('حافظه و داده‌ها', '保存データ'),
              icon: Icons.storage_rounded,
              children: [
                FutureBuilder<int>(
                  future: AppServices.I.db.analysisCacheCount(),
                  builder: (context, snap) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: Text(tr('پاک کردن حافظه‌ی موقت', '一時データを消す')),
                    subtitle: Text(
                      '${faDigits(snap.data ?? 0)} تحلیل جمله‌ی ذخیره‌شده + روماجی محاسبه‌شده',
                      style: TextStyle(fontSize: 12, color: CN.textFaint),
                    ),
                    onTap: () =>
                        _confirm('پاک کردن حافظه‌ی موقت؟', 'تحلیل‌های ذخیره‌شده پاک می‌شوند؛ تاریخچه و علاقه‌مندی‌ها می‌مانند.', () async {
                          await AppServices.I.db.clearAnalysisCache();
                          RomajiMemo.clear();
                          if (context.mounted) showCnSnack(context, 'حافظه‌ی موقت پاک شد');
                        }),
                  ),
                ),
                ListenableBuilder(
                  listenable: AppServices.I.settings,
                  builder: (context, _) => Column(children: [
                    // the three-way choice sits under the title: as a trailing widget it took the whole
                    // tile width on 360 dp phones (ListTile layout error)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.movie_filter_rounded),
                      title: Text(tr('انیمیشن شروع', '起動アニメーション')),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SegmentedButton<String>(
                          key: const Key('intro-mode'),
                          showSelectedIcon: false,
                          segments: [ButtonSegment(value: 'full', label: Text(tr('کامل', 'フル'))), ButtonSegment(value: 'short', label: Text(tr('کوتاه', '短く'))), ButtonSegment(value: 'off', label: Text(tr('خاموش', 'オフ')))],
                          selected: {AppServices.I.settings.introMode},
                          onSelectionChanged: (v) => AppServices.I.settings.setIntroMode(v.first),
                        ),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: AppServices.I.settings.introSound,
                      onChanged: AppServices.I.settings.setIntroSound,
                      title: Text(tr('صدای شمشیر در انیمیشن شروع', '起動アニメーションの効果音')),
                    ),
                  ]),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.graphic_eq_rounded, color: CN.audio),
                  title: Text(tr('صدا و مکالمه', '声と会話')),
                  subtitle: Text('صداها، صدای جایگزین، موتور $onDeviceFa، اعتبار صداها', style: TextStyle(fontSize: 12, color: CN.textFaint)),
                  onTap: () => context.push('/voice'),
                ),
                ListTile(
                  key: const Key('settings-packs'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.download_for_offline_rounded, color: CN.accent),
                  title: Text(tr('بسته‌های دانلودی', 'ダウンロード')),
                  subtitle: Text('محتوای اختیاری (مثل صدای آفلاین ژاپنی) فقط با انتخاب شما دانلود می‌شود', style: TextStyle(fontSize: 12, color: CN.textFaint)),
                  onTap: () => context.push('/packs'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.delete_sweep_outlined),
                  title: Text(tr('پاک کردن تاریخچه', '履歴を消す')),
                  subtitle: Text('علاقه‌مندی‌ها حفظ می‌شوند', style: TextStyle(fontSize: 12, color: CN.textFaint)),
                  onTap: () => _confirm('پاک کردن تاریخچه؟', 'همه‌ی ترجمه‌ها به‌جز علاقه‌مندی‌ها پاک می‌شوند.', () async {
                    final n = await AppServices.I.db.clearHistory();
                    if (context.mounted) showCnSnack(context, '${faDigits(n)} مورد پاک شد');
                  }),
                ),
                ListenableBuilder(
                  listenable: AppServices.I.queue,
                  builder: (context, _) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.pending_actions_outlined),
                    title: Text(tr('صف ترجمه‌های آفلاین', 'オフライン翻訳の待ち列')),
                    subtitle: Text(
                      '${faDigits(AppServices.I.queue.items.length)} مورد',
                      style: TextStyle(fontSize: 12, color: CN.textFaint),
                    ),
                    onTap: () => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true, showDragHandle: true, builder: (_) => const QueueSheet()),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bug_report_outlined),
                  title: Text(tr('پاک کردن گزارش خطاهای برنامه', 'エラー記録を消す')),
                  onTap: () => _confirm('پاک کردن گزارش خطاها؟', 'فقط خطاهای ثبت‌شده روی گوشی پاک می‌شوند.', () async {
                    await AppServices.I.db.clearErrors();
                    if (context.mounted) showCnSnack(context, tr('پاک شد', '消しました'));
                  }),
                ),
              ],
            ).stagger(i++),
            const _About().stagger(i++),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.icon, required this.children});
  final String title;
  final IconData icon;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: CN.card(),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: CN.primary, size: 20),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

class _SetupSheet extends StatefulWidget {
  const _SetupSheet();
  @override
  State<_SetupSheet> createState() => _SetupSheetState();
}

class _SetupSheetState extends State<_SetupSheet> {
  final _code = TextEditingController();
  final _key = TextEditingController();
  bool _busy = false;
  bool _done = false;
  ApiException? _err;

  @override
  void dispose() {
    _code.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_code.text.trim().isEmpty || _key.text.trim().isEmpty) {
      setState(
        () => _err = ApiException(
          ApiErrorKind.badRequest,
          messageFa: 'هر دو فیلد لازم است.',
          fixFa: 'کد راه‌اندازی و کلید Gemini را وارد کنید.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    Haptics.medium();
    try {
      final token = await AppServices.I.api.setup(setupCode: _code.text.trim(), geminiKey: _key.text.trim());
      await AppServices.I.settings.setToken(token);
      _key.clear(); // the Gemini key is never kept on the phone
      if (!mounted) return; // the sheet was closed while the server answered
      setState(() => _done = true);
      Haptics.heavy();
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      if (mounted) Navigator.pop(context, token);
    } on ApiException catch (e) {
      if (mounted) setState(() => _err = e);
      Haptics.heavy();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // scrolls when the form is taller than the sheet (small phone, large text, keyboard, an error note)
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, sheetBottomInset(context, extra: 24)),
      child: AnimatedSwitcher(
        duration: CN.medium,
        child: _done
            ? Column(
                key: const ValueKey('done'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 20),
                  Icon(Icons.verified_rounded, color: CN.accent, size: 84).animate().scale(curve: Curves.elasticOut, duration: 900.ms),
                  const SizedBox(height: 12),
                  const Text('راه‌اندازی انجام شد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 30),
                ],
              )
            : Column(
                key: const ValueKey('form'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('راه‌اندازی یک‌باره', 'かんたん初期設定'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text(
                    'کد راه‌اندازی (که هنگام نصب سرور تعیین شد) و کلید Gemini را وارد کنید. کلید فقط یک بار به سرور خودتان فرستاده می‌شود و روی گوشی ذخیره نمی‌شود؛ سرور یک توکن دسترسی برمی‌گرداند.',
                    style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.8),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _code,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: tr('کد راه‌اندازی', '初期設定コード'), prefixIcon: Icon(Icons.pin_outlined)),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _key,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(labelText: tr('کلید Gemini API', 'Gemini APIキー'), prefixIcon: Icon(Icons.key_rounded)),
                  ),
                  if (_err != null) ...[
                    const SizedBox(height: 10),
                    WarnNote(text: '${_err!.kind.titleFa}: ${_err!.displayFa}\n${_err!.displayFixFa}'),
                  ],
                  const SizedBox(height: 16),
                  PulseButton(label: tr('ثبت و دریافت توکن', '登録してトークンを受け取る'), icon: Icons.lock_open_rounded, loading: _busy, onPressed: _submit),
                ],
              ),
      ),
    );
  }
}

class _About extends StatelessWidget {
  const _About();
  @override
  Widget build(BuildContext context) {
    Widget item(String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: CN.accent),
          ),
          Text(body, style: TextStyle(fontSize: 12.5, color: CN.textDim, height: 1.7)),
        ],
      ),
    );
    return _Section(
      title: tr('درباره', 'このアプリについて'),
      icon: Icons.info_outline_rounded,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Crimson Noir',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.primaryText),
            ),
            const SizedBox(width: 8),
            Text('نسخه‌ی ${faDigits(appVersion)}', style: TextStyle(color: CN.textDim)),
          ],
        ),
        const SizedBox(height: 4),
        Text(tr('مترجم و آموزش ژاپنی ⇄ فارسی', '日本語 ⇄ ペルシア語の翻訳と学習'), style: TextStyle(color: CN.textDim)),
        const SizedBox(height: 14),
        item(
          'KanjiVG',
          'داده‌های ترتیب خطوط: KanjiVG، اثر Ulrich Apel و همکاران، تحت مجوز Creative Commons Attribution-Share Alike 3.0 (CC BY-SA 3.0). kanjivg.tagaini.net',
        ),
        item(
          'JMdict و KANJIDIC2',
          'داده‌های واژه‌نامه و کانجی متعلق به Electronic Dictionary Research and Development Group (EDRDG) است و طبق مجوز EDRDG (CC BY-SA 4.0) استفاده می‌شود. edrdg.org',
        ),
        item(
          tr('معنی‌های فارسی واژه‌نامه', '辞書のペルシア語の意味'),
          'معنی‌های فارسی را هوش مصنوعی از روی داده‌های JMdict ترجمه کرده و در برنامه با همین برچسب مشخص شده‌اند.',
        ),
        item(tr('ترجمه', '翻訳'), 'ترجمه‌ها با مدل‌های Google Gemini/Gemma از طریق سرور شخصی شما انجام می‌شود.'),
        item(tr('قلم‌ها', 'フォント'), 'Vazirmatn (صابر راستی‌کردار) و Noto Sans JP (Google)، هر دو تحت SIL Open Font License 1.1.'),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => showLicensePage(context: context, applicationName: 'Crimson Noir', applicationVersion: appVersion),
            icon: const Icon(Icons.gavel_rounded, size: 18),
            label: Text(tr('همه‌ی مجوزها', 'すべてのライセンス')),
          ),
        ),
      ],
    );
  }
}
