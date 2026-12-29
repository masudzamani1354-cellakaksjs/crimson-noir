// Settings → صدا: the voice picker, phone-voice fallback (ON by default), the experimental on-device VOICEVOX
// engine with its downloadable voice models, and the credits screen.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../audio/engines/voicevox_device.dart';
import '../../audio/engines/voicevox_ffi.dart';
import '../../audio/karaoke.dart' show KaraokeSync;
import '../../audio/packs.dart';
import '../../audio/voice_descriptions.dart';
import '../../audio/voice_models.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/fa_speak.dart' show showFaVoiceSheet;
import '../../audio/widgets/voice_picker.dart';
import '../../core/platform/desktop.dart';
import '../../core/widgets/cn_widgets.dart';
import '../packs/packs_screen.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

class VoiceSettingsScreen extends StatefulWidget {
  const VoiceSettingsScreen({super.key});
  @override
  State<VoiceSettingsScreen> createState() => _VoiceSettingsScreenState();
}

class _VoiceSettingsScreenState extends State<VoiceSettingsScreen> {
  bool? _shipped;
  Set<String> _installed = {};
  final Map<String, double> _dl = {};
  String? _testResult;
  Map<String, List<VvmSpeaker>> _table = {};
  Map<String, int> _sizes = {};

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  /// Turning the on-device engine on needs the «صدای آفلاین ژاپنی» pack; without it, offer the download.
  Future<void> _setOnDevice(VoiceService vs, bool on) async {
    if (!on) return vs.prefs.setOnDevice(false);
    final pm = PackManager.instance;
    if (!pm.loaded) await pm.refresh();
    if (pm.isInstalled(voicePackId)) return vs.prefs.setOnDevice(true);
    if (!mounted) return;
    final pack = packById(voicePackId)!;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: RubyLabel(tr('بسته‌ی «${pack.titleLabel}» لازم است', '「${pack.titleLabel}」のパックが必要です')),
        content: RubyLabel(tr('برای روشن کردن موتور $onDeviceFa باید این بسته (${faMb(pack.bytes)}) یک بار دانلود شود.', '端末《たんまつ》の音声エンジンを使うには、このパック（${(pack.bytes / 1048576).toStringAsFixed(1)} MB）を一度ダウンロードする必要があります。')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('بعداً', 'あとで'))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: CN.audio, foregroundColor: CN.onAudio), onPressed: () => Navigator.pop(c, true), child: Text(tr('دانلود', 'ダウンロード'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    if (!await confirmPackDownload(context, pack.bytes)) return;
    try {
      await pm.install(pack);
      await vs.prefs.setOnDevice(true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('دانلود نشد: $e', 'ダウンロードできませんでした：$e'))));
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    await VoiceDescriptions.load();
    final t = await VoiceModels.table();
    final sz = await VoiceModels.sizesMb();
    final s = await VoicevoxDevice.instance.shipped();
    Set<String> inst = {};
    if (s) {
      try {
        inst = await VoicevoxDevice.instance.installedModels();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _shipped = s;
        _installed = inst;
        _table = t;
        _sizes = sz;
      });
    }
  }

  Future<void> _test() async {
    setState(() => _testResult = tr('در حال آزمایش…', 'テスト中…'));
    try {
      final sw = Stopwatch()..start();
      // test with a model that is really on the phone (was always 0.vvm, which fails when only other models are downloaded)
      final dev = VoicevoxDevice.instance;
      final voices = await VoiceModels.voices(await dev.installedModels(), modelsDir: await dev.modelsDir());
      if (voices.isEmpty) {
        setState(() => _testResult = trp('هیچ مدل صدایی $onDeviceFa نیست؛ اول یکی از «مدل‌های صدا» را دانلود کنید.', '端末《たんまつ》に音声モデルがありません。先に「音声モデル」から一つダウンロードしてください。'));
        return;
      }
      final v = voices.first;
      await dev.start();
      final r = await dev.tts('テストです。', v.style, v.vvm, const VvProsody());
      if (!mounted) return;
      setState(() => _testResult = tr('کار می‌کند ✓ (${v.speaker} · ${r.wav.length ~/ 1024} KB در ${sw.elapsedMilliseconds} ms)', '動きました ✓（${v.speaker}・${r.wav.length ~/ 1024} KB・${sw.elapsedMilliseconds} ms）'));
    } catch (e) {
      if (mounted) setState(() => _testResult = tr('کار نکرد: $e', '動きませんでした：$e'));
    }
  }

  Widget _faVoiceTile(BuildContext context) => ListTile(
        key: const Key('fa-voice-tile'),
        leading: Icon(Icons.record_voice_over_rounded, color: CN.audio),
        title: Text(tr('صدای فارسی', 'ペルシア語の声')),
        subtitle: Text(tr('خودکار: با اینترنت Edge (دلارا/فرید)، بی‌اینترنت Piper (هانیه)', '自動：ネットありは Edge（ディラーラ／ファリド）、ネットなしは Piper（ハーニエ）')),
        onTap: () => showFaVoiceSheet(context),
      );

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return Scaffold(appBar: AppBar(title: Text(tr('صدا', '声'))), body: Center(child: Text(tr('سرویس صدا در دسترس نیست.', '音声サービスが使えません。'))));
    final cat = vs.catalog;
    // every model of the VOICEVOX release (vvm_metas.json), plus any the catalog uses
    final vvms = {..._table.keys, for (final s in cat.slots) for (final e in s.emotions.values) e.vvm}.toList()
      ..sort((a, b) => (a.startsWith('n') ? 1000 : int.tryParse(a.split('.').first) ?? 999).compareTo(b.startsWith('n') ? 1000 : int.tryParse(b.split('.').first) ?? 999));
    return Scaffold(
      appBar: AppBar(title: Text(tr('صدا', '声'))),
      body: ListenableBuilder(
        listenable: vs.prefs,
        builder: (context, _) => ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            // Japanese-speaker side: Persian (the language being learned) comes first
            if (AppSide.of(context) == AppSide.ja) _faVoiceTile(context),
            SwitchListTile(
              value: vs.prefs.phoneFallback && !_noSystemTts,
              onChanged: _noSystemTts ? null : vs.prefs.setPhoneFallback,
              title: RubyLabel(tr('صدای جایگزین (صدای $deviceFa)', '代わりの声（端末《たんまつ》の声）')),
              subtitle: Text(_noSystemTts
                  ? tr('روی لینوکس موتور گفتار سیستمی در دسترس برنامه نیست؛ VOICEVOX روی همین کامپیوتر و صداهای آنلاین کار می‌کنند.', 'Linux では、システムの読み上げをアプリから使えません。このパソコンの VOICEVOX とオンラインの声は使えます。')
                  : trp('وقتی سهمیه تمام شود یا موتوری خطا بدهد، با صدای خود $deviceFa خوانده شود (با نشان «صدای جایگزین»).', '回数の上限に来たときや、エンジンがエラーになったときは、端末《たんまつ》の声で読みます（「代わりの声」の印がつきます）。')),
            ),
            ListenableBuilder(
              listenable: PackManager.instance,
              builder: (context, _) {
                final have = PackManager.instance.isInstalled(irodoriPackId);
                return SwitchListTile(
                  key: const Key('irodori-dialogues'),
                  value: vs.prefs.irodoriDialogues,
                  onChanged: vs.prefs.setIrodoriDialogues,
                  title: Text(tr('گفت‌وگوها با Irodori', 'Irodori で会話')),
                  subtitle: Text(have
                      ? tr('جمله‌های گفت‌وگوهای آماده با کلیپ‌های Irodori-TTS و حالت احساسی هر جمله پخش می‌شوند (کارائوکه هم دارد). جمله‌ای که کلیپ Irodori ندارد با موتور همیشگی و نشان «جایگزین» خوانده می‌شود.', '用意された会話の文は、Irodori-TTS の音声と、文ごとの気持ちをこめて再生します（カラオケ表示もあります）。Irodori の音声がない文は、いつものエンジンで「代わり」の印をつけて読みます。')
                      : tr('اول بسته‌ی «گفت‌وگوها با Irodori» را از «بسته‌های دانلودی» بگیرید؛ تا آن موقع جمله‌ها با موتور همیشگی و نشان «جایگزین» خوانده می‌شوند.', '先に「ダウンロード」から「Irodori で会話」のパックを入れてください。それまでは、いつものエンジンで「代わり」の印をつけて読みます。')),
                );
              },
            ),
            SwitchListTile(
              key: const Key('stt-gemini-fallback'),
              value: vs.prefs.sttGeminiFallback,
              onChanged: vs.prefs.setSttGeminiFallback,
              title: Text(tr('تبدیل صدا به متن با Gemini (پشتیبان)', 'Gemini で声を文字にする（予備）')),
              subtitle: RubyLabel(tr('در «مکالمه» صدا با تشخیص گفتار خود $deviceFa به متن تبدیل می‌شود و فقط متن فرستاده می‌شود. '
                  'این گزینه فقط وقتی $deviceFa برای آن زبان تشخیص گفتار ندارد، صدای ضبط‌شده را برای Gemini می‌فرستد (پیش‌فرض: خاموش).', '「会話」では、声は端末《たんまつ》の音声認識で文字にして、文字だけを送ります。この設定は、端末《たんまつ》にその言葉の音声認識がないときだけ、録音を Gemini に送ります（最初はオフ）。')),
            ),
            SwitchListTile(
              value: vs.prefs.onDevice,
              onChanged: _shipped == true ? (v) => _setOnDevice(vs, v) : null,
              title: RubyLabel(tr('موتور VOICEVOX $onDeviceFa', '端末《たんまつ》の VOICEVOX エンジン')),
              subtitle: Text(_shipped == null
                  ? '…'
                  : _shipped!
                      ? trp('هر جمله‌ای، بدون اینترنت و بی‌محدودیت. ${faDigits(_installed.length)} مدل صدا $onDeviceFa؛ همه‌ی صداهایشان در «انتخاب صدا» (آیکن بلندگو در هر صفحه) هستند.', 'どんな文でも、インターネットなしで回数の制限なく読めます。端末《たんまつ》の音声モデルは ${_installed.length} 個。声はどれも「声をえらぶ」（各画面のスピーカーのアイコン）にあります。')
                      : trp('این نسخه‌ی برنامه موتور $onDeviceFa را ندارد.', 'このアプリには端末《たんまつ》のエンジンが入っていません。')),
            ),
            if (_shipped == true) ...[
              Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(onPressed: _test, icon: const Icon(Icons.science_rounded), label: Text(tr('آزمایش موتور', 'エンジンのテスト')))),
              if (_testResult != null) Padding(padding: const EdgeInsets.all(6), child: Text(_testResult!)),
              CollapsibleSection(
                title: tr('مدل‌های صدا (دانلود رایگان از VOICEVOX)', '音声モデル（VOICEVOX から無料でダウンロード）'),
                initiallyExpanded: false,
                child: Column(children: [
                  for (final v in vvms)
                    ListTile(
                      dense: true,
                      title: Text(v),
                      subtitle: _table[v] == null
                          ? Text(
                              [for (final s in cat.slots) if (s.emotions.values.any((e) => e.vvm == v)) s.speaker].toSet().join(tr('، ', '、')),
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.right,
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final sp in _table[v]!)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(sp.name, style: const TextStyle(fontFamily: CN.jaFont, fontWeight: FontWeight.w700)),
                                        SpeakerBlurb(speaker: sp.name, styles: [for (final st in sp.styles) st.$1]),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                      trailing: _installed.contains(v)
                          ? Icon(Icons.check_circle_rounded, color: CN.audio)
                          : _dl.containsKey(v)
                              ? SizedBox(width: 60, child: LinearProgressIndicator(value: _dl[v]))
                              : TextButton(
                                  onPressed: () async {
                                    setState(() => _dl[v] = 0);
                                    try {
                                      await VoicevoxDevice.instance.download(v, cat.vvmUrl, (x) => setState(() => _dl[v] = x));
                                    } catch (e) {
                                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('دانلود نشد: $e', 'ダウンロードできませんでした：$e'))));
                                    }
                                    _dl.remove(v);
                                    await _refresh();
                                  },
                                  child: Text('${_sizes[v] ?? cat.vvmSizesMb[v] ?? 60} MB'),
                                ),
                    ),
                ]),
              ),
            ],
            ListTile(
              key: const Key('voice-packs'),
              leading: Icon(Icons.download_for_offline_rounded, color: CN.audio),
              title: Text(tr('بسته‌های دانلودی', 'ダウンロード')),
              subtitle: Text(tr('موتور + Open JTalk + مدل‌های 0.vvm و 15.vvm (۶ شخصیت، ۲۰ سبک)؛ مدل‌های دیگر در «مدل‌های صدا» بالا', 'エンジン＋Open JTalk＋モデル 0.vvm と 15.vvm（6人・20スタイル）。ほかのモデルは上の「音声モデル」にあります')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PacksScreen())).then((_) => _refresh()),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.record_voice_over_rounded, color: CN.audio),
              title: Text(tr('انتخاب صدا (برای همه‌ی صفحه‌ها)', '声をえらぶ（全部の画面）')),
              subtitle: Text('${vs.prefs.packVoice?.labelFa ?? cat.slotLabelFa(cat.slot(vs.prefs.selection.slot))} / ${cat.emotionsFa[vs.prefs.selection.emotion]}'),
              onTap: () => showVoicePicker(context).then((_) => _refresh()),
            ),
            if (AppSide.of(context) != AppSide.ja) _faVoiceTile(context),
            const _KaraokeSyncTile(),
            ListTile(
              leading: Icon(Icons.favorite_rounded, color: CN.primary),
              title: Text(tr('اعتبار صداها (Credits)', '声のクレジット')),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CreditsScreen())),
            ),
          ],
        ),
      ),
    );
  }
}

class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final cat = VoiceService.maybe?.catalog;
    return Scaffold(
      appBar: AppBar(title: Text(tr('اعتبار صداها', '声のクレジット'))),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          GoldNote(text: tr('صداهای ژاپنی این برنامه با VOICEVOX ساخته شده‌اند (رایگان، با ذکر نام). از قوانین هر شخصیت پیروی می‌شود.', 'このアプリの日本語の声は VOICEVOX で作っています（無料・名前の表示あり）。キャラクターごとの決まりを守っています。')),
          const SizedBox(height: 8),
          for (final (credit, role) in cat?.credits ?? const <(String, String)>[])
            ListTile(dense: true, leading: Icon(Icons.record_voice_over_rounded, color: CN.audio), title: Text(credit, textDirection: TextDirection.ltr), subtitle: Text(role)),
          FutureBuilder<Map<String, List<VvmSpeaker>>>(
            future: VoiceModels.table(),
            builder: (context, snap) {
              final names = <String>{for (final l in (snap.data ?? const <String, List<VvmSpeaker>>{}).values) for (final sp in l) sp.name}
                ..removeAll({for (final (c, _) in cat?.credits ?? const <(String, String)>[]) c.replaceFirst('VOICEVOX:', '')});
              if (names.isEmpty) return const SizedBox.shrink();
              return ListTile(
                dense: true,
                leading: Icon(Icons.library_music_rounded, color: CN.audio),
                title: Text(tr('صداهای دانلودی (انتخاب صدا)', 'ダウンロードした声（声をえらぶ）')),
                subtitle: Text(names.map((n) => 'VOICEVOX:$n').join(tr('، ', '、')), textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              );
            },
          ),
          const Divider(),
          const ListTile(dense: true, title: Text('VOICEVOX CORE 0.17.1 · ONNX Runtime (VOICEVOX build) · Open JTalk dictionary'), subtitle: Text('https://voicevox.hiroshiba.jp — MIT / modified BSD; voice models under each character\'s terms')),
          ListTile(dense: true, title: Text(tr('Gemini TTS (اختیاری، آنلاین)', 'Gemini TTS（使うかは自由・オンライン）')), subtitle: Text('gemini-3.8-flash-tts · gemini-3.8-flash-lite-tts')),
          ListTile(dense: true, title: Text(tr('فهرست گرامر JLPT', 'JLPT 文法の一覧')), subtitle: RubyLabel(tr('JLPTsensei.com (فهرست نکات N5–N1)', 'JLPTsensei.com（N5〜N1 の項目《こうもく》一覧）'))),
          ListTile(dense: true, title: Text(tr('افکت‌ها', 'エフェクト')), subtitle: RubyLabel(tr('پردازش صدای خود برنامه (Dart DSP)، $onDeviceFa و رایگان', 'アプリ自身の音声処理（Dart DSP）。端末《たんまつ》で動き、無料'))),
          ListTile(dense: true, title: Text(tr('آیدل مجازی', 'バーチャルアイドル')), subtitle: Text(tr('صدای VOICEVOX:冥鳴ひまり (پخته و آرام)؛ هیچ صدای هاتسونه میکو یا شبیه‌سازی آن استفاده نشده است.', '声は VOICEVOX：冥鳴ひまり（大人っぽく落ち着いた声）。初音ミクの声やそのまねは使っていません。'))),
        ],
      ),
    );
  }
}

/// Linux builds have no system TTS plugin (flutter_tts supports Android, iOS, macOS, Windows, web).
bool get _noSystemTts => hostOs == 'linux';


/// «همگام‌سازی هایلایت» / 「ハイライトの合わせ」: shifts the word highlight against the audio (ms), saved on the device.
class _KaraokeSyncTile extends StatefulWidget {
  const _KaraokeSyncTile();
  @override
  State<_KaraokeSyncTile> createState() => _KaraokeSyncTileState();
}

class _KaraokeSyncTileState extends State<_KaraokeSyncTile> {
  @override
  Widget build(BuildContext context) {
    final v = KaraokeSync.offsetMs;
    return ListTile(
      key: const Key('karaoke-sync'),
      leading: Icon(Icons.sync_rounded, color: CN.audio),
      title: Text(tr('همگام‌سازی هایلایت با صدا', 'ハイライトと声を合わせる')),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('اگر کلمه‌ی رنگی از صدا عقب است به سمت «زودتر» ببرید (${faDigits(v)} میلی‌ثانیه).', '色のつく言葉が声より遅れるときは「早く」へ（$v ミリ秒）。')),
        Slider(
          min: KaraokeSync.min.toDouble(),
          max: KaraokeSync.max.toDouble(),
          divisions: 16,
          value: v.toDouble(),
          label: tr(v >= 0 ? '${faDigits(v)}+ زودتر' : '${faDigits(-v)} دیرتر', v >= 0 ? '+$v 早く' : '${-v} 遅く'),
          onChanged: (x) {
            setState(() => KaraokeSync.offsetMs = x.round());
            SharedPreferences.getInstance().then((p) => p.setInt('karaoke.offset_ms', KaraokeSync.offsetMs)).catchError((_) => true);
          },
        ),
      ]),
    );
  }
}
