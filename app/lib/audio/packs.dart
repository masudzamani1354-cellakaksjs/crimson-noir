// Optional content packs («بسته‌های دانلودی»). Nothing here ships in the APK: each pack downloads only when the
// user asks for it, every file SHA256-checked, and a pack counts as installed only when ALL its files are.
// The list is plain data: add a pack (e.g. extra grammar audio) by adding a const entry and, for a new
// file kind, a branch in [DevicePackBackend].
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart' show IconData, Icons;

import '../features/readings/mecari/mecari_device.dart';
import 'engines/voicevox_device.dart';
import 'fa/fa_voices.dart';
import 'fa/piper_device.dart';
import 'asr/asr_models.dart';
import 'asr/tinyasr_ffi.dart';
import 'irodori_pack.dart';
import '../core/platform/desktop.dart';
import '../core/mode/app_side.dart';

enum PackFileKind { openJtalkDict, vvm, mecariModel, irodoriPack, piperFa, asrModel }

class PackFile {
  const PackFile({required this.kind, required this.name, required this.url, required this.bytes, required this.sha256});
  final PackFileKind kind;
  final String name;
  final String url;
  final int bytes;
  final String sha256;
}

class DownloadPack {
  const DownloadPack({required this.id, required String titleFa, required String descFa, required this.files, this.icon, this.titleJa, this.descJa})
      : _titleFa = titleFa,
        _descFa = descFa;
  final String id;

  /// Card icon (default: the voice icon).
  final IconData? icon;
  final String _titleFa, _descFa;

  /// Plain-Japanese texts for the Japanese-speaker side (ruby 《》 rendered as 漢字（かな）).
  final String? titleJa, descJa;
  String get titleFa => isJaSide && titleJa != null ? plainRuby(titleJa!) : _titleFa;
  String get descFa => isJaSide && descJa != null ? plainRuby(descJa!) : _descFa;

  /// For [RubyLabel]: on the Japanese side the ruby markup itself (furigana drawn above the kanji), else Persian.
  String get titleLabel => isJaSide && titleJa != null ? titleJa! : _titleFa;
  String get descLabel => isJaSide && descJa != null ? descJa! : _descFa;
  final List<PackFile> files;
  int get bytes => files.fold(0, (a, f) => a + f.bytes);
}

/// On-device Japanese voice: VOICEVOX needs the Open JTalk dictionary plus at least one voice model.
const voicePackId = 'voice-offline-ja';

final List<DownloadPack> kDownloadPacks = [
  DownloadPack(
    id: voicePackId,
    titleFa: 'صدای آفلاین ژاپنی',
    titleJa: '日本語《にほんご》のオフライン音声《おんせい》',
    descJa: '端末《たんまつ》で動く VOICEVOX：発音の辞書 Open JTalk と、音声モデル 0.vvm・15.vvm（6人・20スタイル：四国めたん、ずんだもん、春日部つむぎ、雨晴はう、青山龍星、小夜/SAYO）。どんな文でもインターネットなしで読めます。ほかのモデルは「設定 → 声 → 音声モデル」から。ダウンロードした声は全部「声をえらぶ」に出ます。',
    descFa: 'موتور VOICEVOX $onDeviceFa: واژه‌نامه‌ی تلفظ Open JTalk + دو مدل صدای 0.vvm و 15.vvm با ۶ شخصیت و ۲۰ سبک (四国めたん، ずんだもん، 春日部つむぎ، 雨晴はう، 青山龍星، 小夜/SAYO). هر جمله‌ای، بدون اینترنت. مدل‌های بیشتر: «تنظیمات ← صدا ← مدل‌های صدا»؛ همه‌ی صداهای دانلودشده در «انتخاب صدا» می‌آیند.',
    files: [
      PackFile(
        kind: PackFileKind.openJtalkDict,
        name: 'open_jtalk_dic_utf_8-1.11.tar.gz',
        url: VoicevoxDevice.dictUrl,
        bytes: 23646843,
        sha256: VoicevoxDevice.dictSha256,
      ),
      PackFile(
        kind: PackFileKind.vvm,
        name: '0.vvm',
        url: 'https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/0.vvm',
        bytes: 59308488,
        sha256: 'ecd35374d4182cd883cba5040376f7f888cc6ba248b1c2f4cea07cdb34bb1318',
      ),
      PackFile(
        kind: PackFileKind.vvm,
        name: '15.vvm',
        url: 'https://github.com/VOICEVOX/voicevox_vvm/releases/download/0.17.1/15.vvm',
        bytes: 67265793,
        sha256: 'c29b0c0f8e332fcedc2a5de4b4426feb75fc9f587c314da99af8dbc964287221',
      ),
    ],
  ),
  DownloadPack(
    id: mecariPackId,
    titleFa: 'خوانش و آکسان آفلاین (Mecari)',
    titleJa: 'オフラインの読《よ》みとアクセント（Mecari）',
    descJa: 'Google Mecari の公式モデル（readings_pitch、models-20261223、Apache-2.0）：訳した文や自分の文など、自由な文の漢字のふりがなと音の高さ（アクセント）を、端末《たんまつ》でインターネットなしで出します。アプリの中のレッスンや会話は、これがなくても読みがついています。',
    descFa: 'مدل رسمی Google Mecari (readings_pitch، انتشار models-20261223، مجوز Apache-2.0): فوریگانای کانجی‌ها و الگوی زیر و بمی (آکسان) برای متن‌های آزاد مثل نتیجه‌ی ترجمه و «جمله‌ی خودم»، $onDeviceFa و بدون اینترنت. درس‌ها و گفت‌وگوهای داخل برنامه بدون این دانلود هم خوانش دارند.',
    icon: Icons.translate_rounded,
    files: [
      PackFile(
        kind: PackFileKind.mecariModel,
        name: MecariModelFile.name,
        url: MecariModelFile.url,
        bytes: MecariModelFile.bytes,
        sha256: MecariModelFile.sha256,
      ),
    ],
  ),
  DownloadPack(
    id: irodoriPackId,
    titleFa: 'گفت‌وگوها با Irodori',
    titleJa: 'Irodori で会話《かいわ》',
    descJa: 'Irodori-TTS v5-Small（MIT ライセンス）の声で、用意された会話の文を、文ごとの気持ちをこめて読みます（使うのはモデルが公式に用意した設定だけ：声と話し方の説明＋気持ちのラベル）。11.9億パラメーターのモデルは端末《たんまつ》では動かないので、音声は前もって作ってあります。どの文も Whisper で聞き取りを確かめ、聞き取りにくいものやこわれたものは外しました。自由な文はこれまでどおり VOICEVOX で読みます。入れたあとは「設定 → 声」か、声をえらぶ画面のエンジン「Irodori」から。',
    descFa: 'صدای Irodori-TTS v5-Small (مجوز MIT) برای جمله‌های گفت‌وگوهای آماده، با حالت احساسی هر جمله (فقط کنترل‌های مستند خود مدل: توضیح صدا و سبک + برچسب حالت). این مدل ۱٫۱۹ میلیارد پارامتری $onDeviceFa اجرا نمی‌شود، پس کلیپ‌ها از قبل ساخته شده‌اند: خوانش هر جمله با Whisper بررسی شده و کلیپ‌های نامفهوم یا خراب کنار گذاشته شده‌اند. متن آزاد همچنان با VOICEVOX خوانده می‌شود. بعد از نصب: «تنظیمات ← صدا» یا موتور «Irodori» در انتخاب صدا.',
    icon: Icons.record_voice_over_rounded,
    files: [
      PackFile(
        kind: PackFileKind.irodoriPack,
        name: IrodoriPackFile.name,
        url: IrodoriPackFile.path,
        bytes: IrodoriPackFile.bytes,
        sha256: IrodoriPackFile.sha256,
      ),
    ],
  ),
  if (piperPlatformSupported)
    for (final v in kPiperFaVoices) piperPack(v),
  if (asrPacksOffered)
    for (final lang in const ['fa', 'ja']) asrPack(lang),
];

/// Offline speech recognition (TinyASR) is offered where this build carries libtinyasr (the Linux desktop build:
/// Linux has no system recognizer). Android and Windows use the system's own recognizer.
bool get asrPacksOffered => !kIsWeb && hostOs == 'linux' && TinyAsrLib.bundled();

/// TinyASR recognizer for [lang] (fa | ja) + the shared Silero VAD, from the app's server (SHA-256 checked).
DownloadPack asrPack(String lang) {
  final m = asrModels[lang]!;
  final fa = lang == 'fa';
  return DownloadPack(
    id: asrPackId(lang),
    titleFa: fa ? 'تشخیص گفتار آفلاین فارسی' : 'تشخیص گفتار آفلاین ژاپنی',
    titleJa: fa ? 'ペルシア語《ご》のオフライン音声認識《おんせいにんしき》' : '日本語《にほんご》のオフライン音声認識《おんせいにんしき》',
    descFa: 'لینوکس تشخیص گفتار سیستمی ندارد؛ با این بسته میکروفون برنامه (مکالمه، درس‌ها، دستیار، آزمایشگاه تلفظ) ${fa ? 'فارسی' : 'ژاپنی'} را $onDeviceFa به متن تبدیل می‌کند. صدای شما از دستگاه بیرون نمی‌رود. مدل TinyASR (مجوز Apache-2.0) به‌همراه Silero VAD، از سرور برنامه. ضبط صدا با parecord (بسته‌ی pulseaudio-utils یا pipewire-pulse) انجام می‌شود.',
    descJa: 'Linux にはシステムの音声認識《おんせいにんしき》がありません。これを入れると、アプリのマイク（会話《かいわ》・レッスン・アシスタント・発音《はつおん》ラボ）が${fa ? 'ペルシア語' : '日本語'}をこのパソコンの中で文字にします。声はパソコンの外に出ません。モデルは TinyASR（Apache-2.0）と Silero VAD で、アプリのサーバーからダウンロードします。録音《ろくおん》には parecord（pulseaudio-utils か pipewire-pulse）を使います。',
    icon: Icons.mic_rounded,
    files: [
      PackFile(kind: PackFileKind.asrModel, name: m.name, url: '/v1/asr/model/${m.name}', bytes: m.bytes, sha256: m.sha256),
      PackFile(kind: PackFileKind.asrModel, name: asrVad.name, url: '/v1/asr/model/${asrVad.name}', bytes: asrVad.bytes, sha256: asrVad.sha256),
    ],
  );
}

/// Packs in display order: on the Japanese-speaker side the Persian voices (the language being learned) come first,
/// Haaniye first; the Persian-speaker side keeps the list as is (Japanese first).
List<DownloadPack> packsInSideOrder(List<DownloadPack> packs, bool jaSide) {
  if (!jaSide) return packs;
  final fa = [for (final p in packs) if (p.files.any((f) => f.kind == PackFileKind.piperFa)) p];
  return [...fa, for (final p in packs) if (!fa.contains(p)) p];
}

/// Irodori-TTS clips of the dialogue lines (generated offline; the model cannot run on a phone).
const irodoriPackId = 'irodori-dialogues';

/// Offline Persian voice (Piper fa_IR via sherpa-onnx), one pack per voice; PackFile.name is the voice id.
DownloadPack piperPack(PiperVoice v) => DownloadPack(
      id: v.packId,
      titleFa: 'صدای آفلاین فارسی: ${v.nameFa}',
      titleJa: 'ペルシア語《ご》のオフライン音声《おんせい》：${v.nameFa}',
      descJa: '端末《たんまつ》で動く Piper。無料で回数の制限なし、インターネットもいりません。${v.noteFa}。ふつうの話し方だけです（このモデルには気持ちの表現がありません）。ライセンス：${v.licenseFa}。エンジン：sherpa-onnx と espeak-ng。',
      descFa: 'Piper $onDeviceFa، رایگان و بی‌محدودیت، بدون اینترنت. ${v.noteFa}. فقط لحن عادی (این مدل‌ها حالت احساسی ندارند). مجوز: ${v.licenseFa}. موتور: sherpa-onnx با espeak-ng.',
      icon: Icons.record_voice_over_outlined,
      files: [PackFile(kind: PackFileKind.piperFa, name: v.id, url: v.url, bytes: v.bytes, sha256: v.sha256)],
    );

/// Google Mecari model for on-device furigana + pitch accent of free text.
const mecariPackId = 'mecari-readings';

DownloadPack? packById(String id) {
  for (final p in kDownloadPacks) {
    if (p.id == id) return p;
  }
  return null;
}

/// Where pack files live; swapped for a fake in tests.
abstract class PackBackend {
  Future<bool> installed(PackFile f);
  Future<void> fetch(PackFile f, void Function(double) progress);
  Future<void> remove(PackFile f);
}

class DevicePackBackend implements PackBackend {
  const DevicePackBackend();
  VoicevoxDevice get _vv => VoicevoxDevice.instance;
  MecariModelStore get _mec => MecariDevice.instance.store;

  @override
  Future<bool> installed(PackFile f) async => switch (f.kind) {
        PackFileKind.openJtalkDict => _vv.dictInstalled(),
        PackFileKind.vvm => (await _vv.installedModels()).contains(f.name),
        PackFileKind.mecariModel => _mec.installed(),
        PackFileKind.irodoriPack => IrodoriStore.instance.installed(),
        PackFileKind.piperFa => PiperDevice.instance.installed(piperVoiceById(f.name)!),
        PackFileKind.asrModel => AsrModelStore.instance.installed(asrFileByName(f.name)!),
      };

  @override
  Future<void> fetch(PackFile f, void Function(double) progress) => switch (f.kind) {
        PackFileKind.openJtalkDict => _vv.downloadDict(progress),
        PackFileKind.vvm => _vv.download(f.name, f.url, progress, sha256: f.sha256),
        PackFileKind.mecariModel => _mec.download(progress),
        PackFileKind.irodoriPack => IrodoriStore.instance.download(progress),
        PackFileKind.piperFa => PiperDevice.instance.download(piperVoiceById(f.name)!, progress),
        PackFileKind.asrModel => AsrModelStore.instance.download(asrFileByName(f.name)!, progress),
      };

  @override
  Future<void> remove(PackFile f) => switch (f.kind) {
        PackFileKind.openJtalkDict => _vv.deleteDict(),
        PackFileKind.vvm => _vv.deleteModel(f.name),
        PackFileKind.mecariModel => _mec.remove(),
        PackFileKind.irodoriPack => IrodoriStore.instance.remove(),
        PackFileKind.piperFa => PiperDevice.instance.remove(piperVoiceById(f.name)!),
        PackFileKind.asrModel => AsrModelStore.instance.remove(asrFileByName(f.name)!),
      };
}

enum PackState { notInstalled, downloading, installed }

/// Status + downloads of every pack; the packs screen and the voice settings listen to it.
class PackManager extends ChangeNotifier {
  PackManager({PackBackend? backend, List<DownloadPack>? packs})
      : backend = backend ?? const DevicePackBackend(),
        packs = packs ?? kDownloadPacks;

  static PackManager? _instance;
  static PackManager get instance => _instance ??= PackManager();
  @visibleForTesting
  static set instance(PackManager m) => _instance = m;

  final PackBackend backend;
  final List<DownloadPack> packs;
  final Map<String, bool> _installed = {};
  final Map<String, double> _progress = {}; // packId → 0..1 while downloading
  final Map<String, String> errors = {};
  bool loaded = false;

  PackState state(DownloadPack p) => _progress.containsKey(p.id)
      ? PackState.downloading
      : (_installed[p.id] ?? false)
          ? PackState.installed
          : PackState.notInstalled;
  double progress(DownloadPack p) => _progress[p.id] ?? 0;
  bool isInstalled(String id) => _installed[id] ?? false;

  List<DownloadPack> get pending => [for (final p in packs) if (state(p) == PackState.notInstalled) p];
  bool get anyDownloading => _progress.isNotEmpty;

  /// Byte-weighted progress over every pack currently downloading (for «دانلود همه»).
  double? get combinedProgress {
    if (_progress.isEmpty) return null;
    var total = 0, done = 0.0;
    for (final p in packs) {
      final x = _progress[p.id];
      if (x == null) continue;
      total += p.bytes;
      done += x * p.bytes;
    }
    return total == 0 ? 0 : done / total;
  }

  Future<void> refresh() async {
    for (final p in packs) {
      var ok = true;
      try {
        for (final f in p.files) {
          if (!await backend.installed(f)) {
            ok = false;
            break;
          }
        }
      } catch (_) {
        ok = false;
      }
      _installed[p.id] = ok;
    }
    loaded = true;
    notifyListeners();
  }

  /// Downloads every missing file of [p] (already-present files are kept). Throws on failure.
  Future<void> install(DownloadPack p) async {
    if (_progress.containsKey(p.id)) return;
    errors.remove(p.id);
    _progress[p.id] = 0;
    notifyListeners();
    try {
      var base = 0;
      for (final f in p.files) {
        if (!await backend.installed(f)) {
          await backend.fetch(f, (x) {
            _progress[p.id] = (base + x.clamp(0.0, 1.0) * f.bytes) / p.bytes;
            notifyListeners();
          });
        }
        base += f.bytes;
        _progress[p.id] = base / p.bytes;
        notifyListeners();
      }
    } catch (e) {
      errors[p.id] = '$e';
      rethrow;
    } finally {
      _progress.remove(p.id);
      await refresh();
    }
  }

  /// «دانلود همه»: every pending pack at once (concurrently); returns the packs that failed.
  Future<List<DownloadPack>> installAll({Set<String> except = const {}}) async {
    final todo = [for (final p in pending) if (!except.contains(p.id)) p];
    final failed = <DownloadPack>[];
    await Future.wait([
      for (final p in todo)
        install(p).catchError((Object _) {
          failed.add(p);
        }),
    ]);
    return failed;
  }

  /// Makes a just-downloaded pack the one in use, so the user hears / sees it at once (no restart, no hunting in
  /// settings): a Persian offline voice becomes the voice used when there is no internet (online the Iranian Edge voice
  /// keeps reading), the Japanese offline voice turns
  /// the on-device engine on. Mecari and Irodori need nothing (readings appear on the next sentence; the Irodori
  /// clips are read when the dialogue plays). Returns false when there is nothing to switch.
  Future<bool> useNow(DownloadPack p, {FaVoicePrefs? fa, Future<void> Function(bool on)? setOnDevice}) async {
    if (!isInstalled(p.id)) return false;
    for (final f in p.files) {
      if (f.kind == PackFileKind.piperFa) {
        final prefs = fa ?? await FaVoicePrefs.load();
        // the downloaded voice becomes THE offline Persian voice; the engine stays «خودکار» (or the user's own
        // online pick), so online the Iranian Edge voice still reads and Piper takes over without internet. Forcing
        // Piper here made every Persian sentence robotic and unclear (user report 2026-12-31, build 35).
        prefs.piperVoice = f.name;
        if (prefs.engine == FaEngine.piper) prefs.engine = FaEngine.auto;
        return true;
      }
      if (f.kind == PackFileKind.vvm && setOnDevice != null) {
        await setOnDevice(true);
        return true;
      }
    }
    return false;
  }

  /// True when [useNow] has something to switch for [p].
  bool canUseNow(DownloadPack p) => p.files.any((f) => f.kind == PackFileKind.piperFa || f.kind == PackFileKind.vvm);

  Future<void> remove(DownloadPack p) async {
    for (final f in p.files) {
      await backend.remove(f);
    }
    await refresh();
  }
}
