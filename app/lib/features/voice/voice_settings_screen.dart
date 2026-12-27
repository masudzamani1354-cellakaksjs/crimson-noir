// Settings → صدا: the voice picker, phone-voice fallback (ON by default), the experimental on-device VOICEVOX
// engine with its downloadable voice models, and the credits screen.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/engines/voicevox_device.dart';
import '../../audio/engines/voicevox_ffi.dart';
import '../../audio/packs.dart';
import '../../audio/voice_descriptions.dart';
import '../../audio/voice_models.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/platform/desktop.dart';
import '../../core/widgets/cn_widgets.dart';
import '../packs/packs_screen.dart';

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
        title: Text('بسته‌ی «${pack.titleFa}» لازم است'),
        content: Text('برای روشن کردن موتور $onDeviceFa باید این بسته (${faMb(pack.bytes)}) یک بار دانلود شود.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('بعداً')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: CN.audio, foregroundColor: CN.onAudio), onPressed: () => Navigator.pop(c, true), child: const Text('دانلود')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    if (!await confirmPackDownload(context, pack.bytes)) return;
    try {
      await pm.install(pack);
      await vs.prefs.setOnDevice(true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دانلود نشد: $e')));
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
    setState(() => _testResult = 'در حال آزمایش…');
    try {
      final sw = Stopwatch()..start();
      // test with a model that is really on the phone (was always 0.vvm, which fails when only other models are downloaded)
      final dev = VoicevoxDevice.instance;
      final voices = await VoiceModels.voices(await dev.installedModels(), modelsDir: await dev.modelsDir());
      if (voices.isEmpty) {
        setState(() => _testResult = 'هیچ مدل صدایی $onDeviceFa نیست؛ اول یکی از «مدل‌های صدا» را دانلود کنید.');
        return;
      }
      final v = voices.first;
      await dev.start();
      final r = await dev.tts('テストです。', v.style, v.vvm, const VvProsody());
      if (!mounted) return;
      setState(() => _testResult = 'کار می‌کند ✓ (${v.speaker} · ${r.wav.length ~/ 1024} KB در ${sw.elapsedMilliseconds} ms)');
    } catch (e) {
      if (mounted) setState(() => _testResult = 'کار نکرد: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    if (vs == null) return Scaffold(appBar: AppBar(title: const Text('صدا')), body: const Center(child: Text('سرویس صدا در دسترس نیست.')));
    final cat = vs.catalog;
    // every model of the VOICEVOX release (vvm_metas.json), plus any the catalog uses
    final vvms = {..._table.keys, for (final s in cat.slots) for (final e in s.emotions.values) e.vvm}.toList()
      ..sort((a, b) => (a.startsWith('n') ? 1000 : int.tryParse(a.split('.').first) ?? 999).compareTo(b.startsWith('n') ? 1000 : int.tryParse(b.split('.').first) ?? 999));
    return Scaffold(
      appBar: AppBar(title: const Text('صدا')),
      body: ListenableBuilder(
        listenable: vs.prefs,
        builder: (context, _) => ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            SwitchListTile(
              value: vs.prefs.phoneFallback && !_noSystemTts,
              onChanged: _noSystemTts ? null : vs.prefs.setPhoneFallback,
              title: Text('صدای جایگزین (صدای $deviceFa)'),
              subtitle: Text(_noSystemTts
                  ? 'روی لینوکس موتور گفتار سیستمی در دسترس برنامه نیست؛ VOICEVOX روی همین کامپیوتر و صداهای آنلاین کار می‌کنند.'
                  : 'وقتی سهمیه تمام شود یا موتوری خطا بدهد، با صدای خود $deviceFa خوانده شود (با نشان «صدای جایگزین»).'),
            ),
            ListenableBuilder(
              listenable: PackManager.instance,
              builder: (context, _) {
                final have = PackManager.instance.isInstalled(irodoriPackId);
                return SwitchListTile(
                  key: const Key('irodori-dialogues'),
                  value: vs.prefs.irodoriDialogues,
                  onChanged: vs.prefs.setIrodoriDialogues,
                  title: const Text('گفت‌وگوها با Irodori'),
                  subtitle: Text(have
                      ? 'جمله‌های گفت‌وگوهای آماده با کلیپ‌های Irodori-TTS و حالت احساسی هر جمله پخش می‌شوند (کارائوکه هم دارد). جمله‌ای که کلیپ Irodori ندارد با موتور همیشگی و نشان «جایگزین» خوانده می‌شود.'
                      : 'اول بسته‌ی «گفت‌وگوها با Irodori» را از «بسته‌های دانلودی» بگیرید؛ تا آن موقع جمله‌ها با موتور همیشگی و نشان «جایگزین» خوانده می‌شوند.'),
                );
              },
            ),
            SwitchListTile(
              key: const Key('stt-gemini-fallback'),
              value: vs.prefs.sttGeminiFallback,
              onChanged: vs.prefs.setSttGeminiFallback,
              title: const Text('تبدیل صدا به متن با Gemini (پشتیبان)'),
              subtitle: Text('در «مکالمه» صدا با تشخیص گفتار خود $deviceFa به متن تبدیل می‌شود و فقط متن فرستاده می‌شود. '
                  'این گزینه فقط وقتی $deviceFa برای آن زبان تشخیص گفتار ندارد، صدای ضبط‌شده را برای Gemini می‌فرستد (پیش‌فرض: خاموش).'),
            ),
            SwitchListTile(
              value: vs.prefs.onDevice,
              onChanged: _shipped == true ? (v) => _setOnDevice(vs, v) : null,
              title: Text('موتور VOICEVOX $onDeviceFa'),
              subtitle: Text(_shipped == null
                  ? '…'
                  : _shipped!
                      ? 'هر جمله‌ای، بدون اینترنت و بی‌محدودیت. ${faDigits(_installed.length)} مدل صدا $onDeviceFa؛ همه‌ی صداهایشان در «انتخاب صدا» (آیکن بلندگو در هر صفحه) هستند.'
                      : 'این نسخه‌ی برنامه موتور $onDeviceFa را ندارد.'),
            ),
            if (_shipped == true) ...[
              Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(onPressed: _test, icon: const Icon(Icons.science_rounded), label: const Text('آزمایش موتور'))),
              if (_testResult != null) Padding(padding: const EdgeInsets.all(6), child: Text(_testResult!)),
              CollapsibleSection(
                title: 'مدل‌های صدا (دانلود رایگان از VOICEVOX)',
                initiallyExpanded: false,
                child: Column(children: [
                  for (final v in vvms)
                    ListTile(
                      dense: true,
                      title: Text(v),
                      subtitle: _table[v] == null
                          ? Text(
                              [for (final s in cat.slots) if (s.emotions.values.any((e) => e.vvm == v)) s.speaker].toSet().join('، '),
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
                                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('دانلود نشد: $e')));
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
              title: const Text('بسته‌های دانلودی'),
              subtitle: const Text('موتور + Open JTalk + مدل‌های 0.vvm و 15.vvm (۶ شخصیت، ۲۰ سبک)؛ مدل‌های دیگر در «مدل‌های صدا» بالا'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PacksScreen())).then((_) => _refresh()),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: Icon(Icons.record_voice_over_rounded, color: CN.audio),
              title: const Text('انتخاب صدا (برای همه‌ی صفحه‌ها)'),
              subtitle: Text('${vs.prefs.packVoice?.labelFa ?? cat.slotLabelFa(cat.slot(vs.prefs.selection.slot))} / ${cat.emotionsFa[vs.prefs.selection.emotion]}'),
              onTap: () => showVoicePicker(context).then((_) => _refresh()),
            ),
            ListTile(
              leading: Icon(Icons.favorite_rounded, color: CN.primary),
              title: const Text('اعتبار صداها (Credits)'),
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
      appBar: AppBar(title: const Text('اعتبار صداها')),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          const GoldNote(text: 'صداهای ژاپنی این برنامه با VOICEVOX ساخته شده‌اند (رایگان، با ذکر نام). از قوانین هر شخصیت پیروی می‌شود.'),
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
                title: const Text('صداهای دانلودی (انتخاب صدا)'),
                subtitle: Text(names.map((n) => 'VOICEVOX:$n').join('، '), textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              );
            },
          ),
          const Divider(),
          const ListTile(dense: true, title: Text('VOICEVOX CORE 0.17.1 · ONNX Runtime (VOICEVOX build) · Open JTalk dictionary'), subtitle: Text('https://voicevox.hiroshiba.jp — MIT / modified BSD; voice models under each character\'s terms')),
          const ListTile(dense: true, title: Text('Gemini TTS (اختیاری، آنلاین)'), subtitle: Text('gemini-3.8-flash-tts · gemini-3.8-flash-lite-tts')),
          const ListTile(dense: true, title: Text('فهرست گرامر JLPT'), subtitle: Text('JLPTsensei.com (فهرست نکات N5–N1)')),
          ListTile(dense: true, title: const Text('افکت‌ها'), subtitle: Text('پردازش صدای خود برنامه (Dart DSP)، $onDeviceFa و رایگان')),
          const ListTile(dense: true, title: Text('آیدل مجازی'), subtitle: Text('صدای VOICEVOX:冥鳴ひまり (پخته و آرام)؛ هیچ صدای هاتسونه میکو یا شبیه‌سازی آن استفاده نشده است.')),
        ],
      ),
    );
  }
}

/// Linux builds have no system TTS plugin (flutter_tts supports Android, iOS, macOS, Windows, web).
bool get _noSystemTts => hostOs == 'linux';
