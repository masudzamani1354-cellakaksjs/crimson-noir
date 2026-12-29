// Offline speech-recognition model files for TinyASR («بسته‌های دانلودی» → «تشخیص گفتار آفلاین»).
//
// TinyASR models (Hugging Face TelegramMessenger/TinyASR, Apache-2.0, pinned revision) are not bundled: they download
// only after the user agrees, through the app's own server (GET /v1/asr/model/<name>, backend asr_models.ts), because
// Hugging Face does not open from Iran. Every .gz is SHA-256 checked against the pinned value below (the same values
// as the backend's ASR_FILES), then unpacked next to it; a marker holding the SHA-256 marks a file complete.
//
//   asr-offline-fa = fa.tzf.gz (35.8 MB) + silero_vad.onnx.gz (1.9 MB, shared)
//   asr-offline-ja = ja.tzf.gz (38.8 MB) + silero_vad.onnx.gz
import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/mode/app_side.dart';
import '../../core/platform/desktop.dart';
import '../engines/voicevox_device.dart';

class AsrModelFile {
  const AsrModelFile(this.name, this.bytes, this.sha256);
  final String name; // as served: fa.tzf.gz
  final int bytes;
  final String sha256; // of the .gz
  String get unpacked => name.substring(0, name.length - 3); // fa.tzf
}

const asrVad = AsrModelFile('silero_vad.onnx.gz', 1936861, '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13');
const asrModels = <String, AsrModelFile>{
  'fa': AsrModelFile('fa.tzf.gz', 35815690, '88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f'),
  'ja': AsrModelFile('ja.tzf.gz', 38764152, 'a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7'),
};

AsrModelFile? asrFileByName(String name) {
  if (name == asrVad.name) return asrVad;
  for (final f in asrModels.values) {
    if (f.name == name) return f;
  }
  return null;
}

/// Pack id of the offline recognizer for [lang] (fa | ja).
String asrPackId(String lang) => 'asr-offline-$lang';

typedef AsrFetch = Future<void> Function(String url, File out, String sha, void Function(double) progress);

class AsrModelStore {
  AsrModelStore({Future<String> Function()? dir, String Function()? baseUrl, AsrFetch? fetch})
      : _dir = dir ?? (() => DesktopPlatform.engineDataDir('asr')),
        _baseUrl = baseUrl,
        _fetch = fetch;
  final Future<String> Function() _dir;
  final String Function()? _baseUrl;
  final AsrFetch? _fetch;

  static AsrModelStore? _instance;
  static AsrModelStore get instance => _instance ??= AsrModelStore();
  static set instance(AsrModelStore s) => _instance = s;

  /// The server address at download time (set by the app at start, like IrodoriStore.serverUrl).
  static String Function()? serverUrl;

  Future<Directory> _root() async {
    final d = Directory(await _dir());
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  Future<String> pathOf(AsrModelFile f) async => p.join((await _root()).path, f.unpacked);
  Future<File> _marker(AsrModelFile f) async => File(p.join((await _root()).path, '${f.unpacked}.sha256'));

  Future<bool> installed(AsrModelFile f) async {
    final m = await _marker(f);
    return m.existsSync() && m.readAsStringSync().trim() == f.sha256 && File(await pathOf(f)).existsSync();
  }

  /// Both files the recognizer for [lang] needs are present.
  Future<bool> ready(String lang) async {
    final m = asrModels[lang];
    return m != null && await installed(m) && await installed(asrVad);
  }

  String _url(AsrModelFile f) {
    final b = (_baseUrl ?? serverUrl)?.call().trim() ?? '';
    if (b.isEmpty) {
      throw FileSystemException(tr('نشانی سرور در تنظیمات نیست؛ مدل تشخیص گفتار از سرور برنامه دانلود می‌شود.', '設定にサーバーのアドレスがありません。音声認識のモデルはアプリのサーバーからダウンロードします。'));
    }
    return '${b.replaceAll(RegExp(r'/+$'), '')}/v1/asr/model/${f.name}';
  }

  /// Downloads [f] (resumable, SHA-256 checked), unpacks the .gz and writes the marker.
  Future<void> download(AsrModelFile f, void Function(double) progress) async {
    final root = await _root();
    final gz = File(p.join(root.path, '${f.name}.part'));
    await (_fetch ?? VoicevoxDevice.fetchVerified)(_url(f), gz, f.sha256, (x) => progress(x * 0.9));
    final out = File(p.join(root.path, '${f.unpacked}.new'));
    try {
      await gz.openRead().transform(gzip.decoder).pipe(out.openWrite());
      final dest = File(await pathOf(f));
      if (dest.existsSync()) dest.deleteSync();
      out.renameSync(dest.path);
      (await _marker(f)).writeAsStringSync(f.sha256);
    } catch (e) {
      if (out.existsSync()) out.deleteSync();
      throw FileSystemException(tr('باز کردن فایل مدل نشد: $e', 'モデルのファイルを開けませんでした：$e'));
    } finally {
      if (gz.existsSync()) gz.deleteSync();
    }
    progress(1);
  }

  /// Removes [f]; the shared VAD stays while a recognizer of another language still needs it.
  Future<void> remove(AsrModelFile f) async {
    if (identical(f, asrVad) || f.name == asrVad.name) {
      for (final m in asrModels.values) {
        if (File(await pathOf(m)).existsSync()) return;
      }
    }
    final m = await _marker(f);
    if (m.existsSync()) m.deleteSync();
    final d = File(await pathOf(f));
    if (d.existsSync()) d.deleteSync();
  }
}
