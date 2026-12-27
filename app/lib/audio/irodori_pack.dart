// Irodori-TTS clip pack («بسته‌های دانلودی» → «گفت‌وگوها با Irodori»).
//
// Irodori-TTS v5-Small (1.19B, FP32) cannot run on the phone, so its voice exists only for FIXED content: the
// dialogue lines were generated offline (tools/irodori/gen_pack.py: kana-checked input, the model's documented
// Voice/Style captions + delivery tags for each line's emotion, Whisper-verified reading, objective quality gate)
// and published as one tar served by the backend (GET /v1/packs/irodori-dialogues). Free text stays on VOICEVOX.
//
// Install: download → SHA-256 must equal [IrodoriPackFile.sha256] → unpack into
// <app support>/irodori/dialogues (its own folder: the VOICEVOX dictionary and models are never touched) →
// a marker file with the SHA-256 marks it complete. Karaoke timings come from the pack's index (Whisper word
// timestamps aligned to the verified kana).
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'engines/voicevox_device.dart';
import '../core/mode/app_side.dart';

/// The published pack (release packs-irodori-v1 asset irodori-dialogues.tar, also in KV pack:irodori-dialogues).
class IrodoriPackFile {
  static const name = 'irodori-dialogues.tar';
  static const packName = 'irodori-dialogues';

  /// Path on the backend; the base URL is the user's server (Settings).
  static const path = '/v1/packs/$packName';
  static const bytes = 1986560;
  static const sha256 = 'eddc882f36255b0ac96f984bbbd48dedef88981accbed9dd9fa9064c5b16bad7';
  static const clips = 139;
}

/// One Irodori clip of a fixed line.
class IrodoriClip {
  const IrodoriClip(this.path, this.moras, this.ms, this.slot, this.emotion);
  final String path;
  final List<(String, int, int)> moras;
  final int ms;
  final String slot;
  final String emotion;
}

class IrodoriStore {
  IrodoriStore({Future<Directory> Function()? supportDir, String Function()? baseUrl, String? sha256})
      : _supportDir = supportDir ?? getApplicationSupportDirectory,
        _baseUrl = baseUrl,
        _sha = sha256 ?? IrodoriPackFile.sha256;
  final Future<Directory> Function() _supportDir;
  final String Function()? _baseUrl;

  /// The SHA-256 the download must have (the published one; tests pass their own).
  final String _sha;

  static IrodoriStore? _instance;
  static IrodoriStore get instance => _instance ??= IrodoriStore();
  static set instance(IrodoriStore s) => _instance = s;

  /// Supplies the server address at download time (set by the app at start).
  static String Function()? serverUrl;

  /// Own folder of the app-support dir (VOICEVOX uses support/voicevox; this never goes there).
  static const folder = 'irodori';

  Future<Directory> packDir() async => Directory(p.join((await _supportDir()).path, folder, 'dialogues'));
  Future<File> _marker() async => File(p.join((await packDir()).path, '.installed'));

  Map<String, IrodoriClip>? _clips;

  /// Installed = unpacked completely from a download whose SHA-256 matched the published one.
  Future<bool> installed() async {
    final m = await _marker();
    return _sha.isNotEmpty && m.existsSync() && m.readAsStringSync().trim() == _sha;
  }

  String _url() {
    final b = (_baseUrl ?? serverUrl)?.call().trim() ?? '';
    if (b.isEmpty) throw FileSystemException(tr('نشانی سرور در تنظیمات نیست؛ بسته‌ی Irodori از سرور برنامه دانلود می‌شود.', '設定にサーバーのアドレスがありません。Irodori のパックはアプリのサーバーからダウンロードします。'));
    return '${b.replaceAll(RegExp(r'/+$'), '')}${IrodoriPackFile.path}';
  }

  /// Downloads (SHA-256 checked) and unpacks. [fetch] is a test seam with the same contract as
  /// [VoicevoxDevice.fetchVerified].
  Future<void> download(void Function(double) progress, {Future<void> Function(String url, File out, String sha, void Function(double) progress)? fetch}) async {
    if (_sha.isEmpty) throw FileSystemException(tr('بسته‌ی Irodori هنوز منتشر نشده است.', 'Irodori のパックはまだ公開されていません。'));
    final dir = await packDir();
    final base = dir.parent;
    if (!base.existsSync()) base.createSync(recursive: true);
    final tmp = File(p.join(base.path, '${IrodoriPackFile.name}.part'));
    await (fetch ?? VoicevoxDevice.fetchVerified)(_url(), tmp, _sha, (x) => progress(x * 0.95));
    final staging = Directory(p.join(base.path, 'dialogues.new'));
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);
    try {
      final tar = TarDecoder().decodeBytes(tmp.readAsBytesSync());
      var n = 0;
      for (final f in tar.files) {
        if (!f.isFile) continue;
        // the tar holds irodori-dialogues/{index.json,stats.json,clips/*.ogg}; keep the part below the top folder
        final parts = p.split(p.normalize(f.name));
        if (parts.contains('..') || parts.length < 2) continue;
        final rel = p.joinAll(parts.sublist(1));
        final out = File(p.join(staging.path, rel));
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(f.content as List<int>);
        n++;
      }
      if (!File(p.join(staging.path, 'index.json')).existsSync() || n < 2) {
        throw FileSystemException(tr('بسته‌ی Irodori کامل نیست (index.json ندارد).', 'Irodori のパックが不完全です（index.json がありません）。'));
      }
      File(p.join(staging.path, '.installed')).writeAsStringSync(_sha);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      staging.renameSync(dir.path);
    } catch (_) {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      rethrow;
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
    _clips = null;
    progress(1);
  }

  Future<void> remove() async {
    _clips = null;
    final dir = await packDir();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// The clip library of the installed pack (empty when not installed).
  Future<Map<String, IrodoriClip>> clips() async {
    final c = _clips;
    if (c != null) return c;
    if (!await installed()) return const {};
    final dir = await packDir();
    final j = jsonDecode(File(p.join(dir.path, 'index.json')).readAsStringSync()) as Map<String, dynamic>;
    final out = <String, IrodoriClip>{};
    for (final e in j.entries) {
      final v = (e.value as Map).cast<String, dynamic>();
      final f = p.join(dir.path, 'clips', v['file'] as String);
      if (!File(f).existsSync()) continue;
      out[e.key] = IrodoriClip(
        f,
        [for (final m in v['moras'] as List) ((m as List)[0] as String, (m[1] as num).toInt(), (m[2] as num).toInt())],
        (v['ms'] as num?)?.toInt() ?? 0,
        v['slot'] as String? ?? '',
        v['emotion'] as String? ?? 'neutral',
      );
    }
    return _clips = out;
  }

  /// Synchronous view after [clips] has loaded once (null before).
  Map<String, IrodoriClip>? get loaded => _clips;
}
