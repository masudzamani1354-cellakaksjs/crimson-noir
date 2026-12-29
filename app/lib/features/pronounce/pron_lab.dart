// «بگو و مقایسه کن» (Persian side, practising Japanese) / 「まねして言《い》う」 (Japanese side, practising Persian):
// listen to the phrase (normal or 0.75 speed), record one take, and get a measured comparison — sounds (recognizer,
// mora / letter level), length (DTW against the on-device reference) and pitch (YIN F0) — plus an optional, labelled
// AI feedback. Every part that could not be measured says why (no offline voice, no recognizer, too quiet …).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../app/theme.dart';
import '../../audio/asr/tinyasr_speech_input.dart';
import '../../audio/dsp/wav.dart';
import '../../audio/speech_input.dart';
import '../../audio/voice_service.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_errors.dart';
import '../../core/mode/app_side.dart';
import '../../core/platform/desktop.dart';
import '../../core/services.dart';
import '../../core/widgets/bidi_text.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';
import '../../romaji/romaji_engine.dart';
import '../assistant/assistant_voice.dart';
import '../assistant/assistant_voice_logic.dart';
import '../voice/pronunciation.dart' show deviceAudioQuery, parseAudioQuery;
import 'pron_check.dart';

// ------------------------------------------------------------------------------------------------ seams

/// Records one take as 16 kHz mono WAV.
abstract class TakeRecorder {
  Future<bool> hasPermission();
  Future<void> start(String path);
  Future<String?> stop();
}

class DeviceTakeRecorder implements TakeRecorder {
  AudioRecorder? _r;
  @override
  Future<bool> hasPermission() => (_r ??= AudioRecorder()).hasPermission();
  @override
  Future<void> start(String path) => (_r ??= AudioRecorder()).start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: path);
  @override
  Future<String?> stop() async => _r?.stop();
}

/// Recognises a recorded file with the phone's recognizer (Android 13+); 'unsupported' elsewhere.
abstract class FileRecognizer {
  Future<SttResult> recognize(String path, String lang);
}

class DeviceFileRecognizer implements FileRecognizer {
  static const _ch = MethodChannel('crimson_noir/stt_file');
  @override
  Future<SttResult> recognize(String path, String lang) async {
    if (hostOs == 'linux') return TinyAsrSpeechInput.I.recognizeWav(path, lang);
    if (!Platform.isAndroid) return const SttResult(SttOutcome.unavailable, error: 'unsupported');
    try {
      final m = await _ch.invokeMapMethod<String, Object?>('recognize', {'path': path, 'lang': lang == 'ja' ? 'ja-JP' : 'fa-IR'});
      final st = m?['status'];
      if (st == 'text') return SttResult(SttOutcome.text, text: (m?['text'] as String?) ?? '', onDevice: m?['onDevice'] == true);
      if (st == 'unsupported') return const SttResult(SttOutcome.unavailable, error: 'unsupported');
      if (st == 'unavailable') return SttResult(SttOutcome.unavailable, error: m?['error'] as String?);
      if (m?['error'] == 'no_match') return const SttResult(SttOutcome.cancelled);
      return SttResult(SttOutcome.error, error: m?['error'] as String?);
    } catch (e) {
      return SttResult(SttOutcome.unavailable, error: 'unsupported');
    }
  }
}

/// Plays the reference WAV or the learner's take.
abstract class TakePlayer {
  Future<void> playBytes(Uint8List wav);
  Future<void> playFile(String path);
  Future<void> stop();
}

class DeviceTakePlayer implements TakePlayer {
  final AudioPlayer _p = AudioPlayer();
  @override
  Future<void> playBytes(Uint8List wav) async {
    await _p.stop();
    await _p.play(BytesSource(wav, mimeType: 'audio/wav'));
  }

  @override
  Future<void> playFile(String path) async {
    await _p.stop();
    await _p.play(DeviceFileSource(path));
  }

  @override
  Future<void> stop() => _p.stop();
}

/// Everything the lab touches outside itself (tests replace every part: no microphone, no engine, no network).
class PronDeps {
  PronDeps({
    TakeRecorder? recorder,
    FileRecognizer? fileStt,
    SpeechInput? liveStt,
    TakePlayer? player,
    this.reference,
    this.readingOf,
    this.accentOf,
    this.api,
    this.reader,
    this.online,
    this.tempDir,
  })  : recorder = recorder ?? DeviceTakeRecorder(),
        fileStt = fileStt ?? DeviceFileRecognizer(),
        liveStt = liveStt ?? defaultSpeechInput,
        player = player ?? DeviceTakePlayer();
  final TakeRecorder recorder;
  final FileRecognizer fileStt;
  final SpeechInput liveStt;
  final TakePlayer player;
  final Future<ReferenceAudio> Function(String text, String lang, double rate)? reference;
  final Future<List<String>?> Function(String japanese)? readingOf;
  final Future<(List<bool>, Set<int>)?> Function(String japanese)? accentOf;
  final PronFeedbackApi? api;
  final AssistantReader? reader;
  final bool Function()? online;
  final Future<String> Function()? tempDir;
}

/// Japanese → pronounced moras with the app's own dictionary reader (particles は/へ/を read wa/e/o). Null when a
/// word's reading is unknown (never guessed).
Future<List<String>?> dictionaryMoras(String ja) async {
  final r = await RomajiEngine.instance.convert(ja);
  final b = StringBuffer();
  for (final t in r.tokens) {
    if (t.surface.trim().isEmpty || RegExp(r'^[\p{P}\p{S}\s]+$', unicode: true).hasMatch(t.surface)) continue;
    if (t.uncertain) return null;
    if (t.pos == '助詞' && t.surface == 'は' && t.romaji == 'wa') {
      b.write('わ');
    } else if (t.pos == '助詞' && t.surface == 'へ' && t.romaji == 'e') {
      b.write('え');
    } else if (t.pos == '助詞' && t.surface == 'を') {
      b.write('お');
    } else if (t.reading != null) {
      b.write(t.reading);
    } else if (RegExp(r'^[\u3040-\u30ffー]+$').hasMatch(t.surface)) {
      b.write(t.surface);
    } else {
      return null;
    }
  }
  return kanaMoras(b.toString());
}

/// VOICEVOX accent phrases → (H/L per mora, devoiced mora indexes); null when the on-device engine is missing.
Future<(List<bool>, Set<int>)?> deviceAccent(String ja) async {
  final (q, _) = await deviceAudioQuery(ja);
  if (q == null) return null;
  final high = <bool>[];
  final dev = <int>{};
  for (final ph in parseAudioQuery(q)) {
    for (final m in ph.moras) {
      if (m.devoiced) dev.add(high.length);
      high.add(m.high);
    }
  }
  return (high, dev);
}

// ------------------------------------------------------------------------------------------------ analysis

class PronResult {
  PronResult({this.cells = const [], this.heard, this.acoustic, this.sounds, this.refNote, this.sttNote, this.readingUnknown = false});
  final List<SoundCell> cells;
  final String? heard;
  final AcousticResult? acoustic;
  final double? sounds;
  final String? refNote; // why length/pitch were not measured
  final String? sttNote; // why sounds were not measured
  final bool readingUnknown;
  double? get length => acoustic?.length;
  double? get pitch => acoustic?.pitch;
  double? get overall => overallScore(sounds: sounds, length: length, pitch: pitch);
}

/// Background isolate entry (DSP takes ~0.2–1 s on a phone).
AcousticResult _compareIso((Uint8List, Uint8List, String, List<(String, int, int)>, List<bool>?, Set<int>) a) {
  final ref = decodeWav(a.$1), user = decodeWav(a.$2);
  return compareTakes(ref: ref.samples, refRate: ref.sampleRate, user: user.samples, userRate: user.sampleRate, lang: a.$3, refMoras: a.$4, accentHigh: a.$5, devoicedIdx: a.$6);
}

Future<AcousticResult> compareWavs(Uint8List refWav, Uint8List userWav, String lang, {List<(String, int, int)> refMoras = const [], List<bool>? accentHigh, Set<int> devoiced = const {}, bool isolate = true}) {
  final args = (refWav, userWav, lang, refMoras, accentHigh, devoiced);
  return isolate ? compute(_compareIso, args) : Future.value(_compareIso(args));
}

// ------------------------------------------------------------------------------------------------ texts

class _PT {
  const _PT(this.ja, this.targetLang);
  final bool ja; // UI side
  final String targetLang; // language being practised
  bool get fa => !ja;
  String get title => ja ? 'まねして言《い》う' : 'بگو و مقایسه کن';
  String get listen => ja ? '聞《き》く' : 'شنیدن';
  String get slow => ja ? 'ゆっくり（0.75）' : 'آهسته (۰٫۷۵)';
  String get record => ja ? '録音《ろくおん》して言う' : 'ضبط کن و بگو';
  String get stopRec => ja ? '終《お》わり' : 'تمام';
  String get recording => ja ? '録音中《ろくおんちゅう》…言ったら「終わり」を押《お》してください' : 'در حال ضبط… بعد از گفتن، «تمام» را بزن';
  String get analysing => ja ? 'くらべています…' : 'دارد مقایسه می‌کند…';
  String get myTake => ja ? '自分の声《こえ》' : 'صدای خودم';
  String get again => ja ? 'もう一度' : 'دوباره';
  String get overall => ja ? '合計《ごうけい》' : 'امتیاز کل';
  String get sounds => ja ? '音《おと》' : 'صداها';
  String get length => ja ? '長《なが》さ' : 'کشش';
  String get pitch => targetLang == 'ja' ? (ja ? '高《たか》さ' : 'زیروبمی') : (ja ? '高《たか》さ・強《つよ》さ' : 'زیروبمی و تکیه');
  String get notMeasured => ja ? '測《はか》れず' : 'اندازه‌گیری نشد';
  String get heardTitle => ja ? '音声認識《おんせいにんしき》が聞き取った文' : 'چیزی که تشخیص گفتار شنید';
  String get soundsTitle => targetLang == 'ja' ? (ja ? '拍《はく》ごとの音' : 'صداها، مورا به مورا') : (ja ? '文字ごとの音' : 'صداها، حرف به حرف');
  String get pitchTitle => ja ? '音の高さ（線：お手本《てほん》、点線：あなた）' : 'زیروبمی (خط پر: نمونه، خط‌چین: شما)';
  String get flagsTitle => ja ? 'なおすところ' : 'جاهایی که باید درست شود';
  String get noFlags => ja ? '大きなずれは見つかりませんでした。' : 'اختلاف بزرگی پیدا نشد.';
  String get secondTake => ja ? '音声認識のためにもう一度言う' : 'یک بار دیگر برای تشخیص گفتار بگو';
  String get sttFileOld => ja
      ? 'この端末《たんまつ》では録音《ろくおん》した声を音声認識《おんせいにんしき》に渡《わた》せません（Android 13 以上が必要）。音のチェックには、下のボタンでもう一度言ってください。長さと高さはさっきの録音で測《はか》りました。'
      : 'این گوشی نمی‌تواند صدای ضبط‌شده را به تشخیص گفتار بدهد (اندروید ۱۳ به بالا لازم است). برای بررسی صداها با دکمه‌ی پایین یک بار دیگر بگو؛ کشش و زیروبمی از همان ضبط قبلی اندازه گرفته شد.';
  String get sttNone => ja ? 'この端末《たんまつ》にはこの言葉の音声認識《おんせいにんしき》がないので、音は測《はか》れませんでした。' : 'این دستگاه برای این زبان تشخیص گفتار ندارد؛ صداها اندازه گرفته نشد.';
  String get sttNoMatch => ja ? '音声認識《おんせいにんしき》が何も聞き取れませんでした。静《しず》かな所《ところ》で、もう少し大きな声で言ってください。' : 'تشخیص گفتار چیزی نشنید. در جای ساکت و کمی بلندتر بگو.';
  String sttError(String e) => ja ? '音声認識《おんせいにんしき》のエラー（$e）。' : 'خطای تشخیص گفتار ($e).';
  String get readingUnknown => ja ? '一部《いちぶ》の言葉の読《よ》み方が辞書《じしょ》にないため、その言葉の音はくらべていません。' : 'خوانش بعضی واژه‌ها در واژه‌نامه نبود؛ صدای آن واژه‌ها مقایسه نشد.';
  String get tooQuiet => ja ? '録音がとても小さいか短すぎます。もう一度、はっきり言ってください。' : 'ضبط خیلی آرام یا کوتاه بود. دوباره واضح‌تر بگو.';
  String get noMic => ja ? 'マイクの許可《きょか》がありません。' : 'اجازه‌ی میکروفون داده نشده است.';
  String get desktopNoRec => ja ? 'この端末《たんまつ》では録音できませんでした。' : 'روی این دستگاه ضبط صدا ممکن نشد.';
  String get ai => ja ? 'AIのフィードバック' : 'بازخورد هوش مصنوعی';
  String get aiLabel => ja ? 'AIのフィードバック（まちがいの可能性《かのうせい》あり）' : 'بازخورد هوش مصنوعی — ممکن است اشتباه باشد';
  String get aiAsk => ja ? 'AIに聞《き》いてもらう' : 'از هوش مصنوعی هم بپرس';
  String get aiNote => ja ? '録音をサーバー経由《けいゆ》で Gemini に送ります（押《お》したときだけ）。' : 'ضبط شما فقط با زدن این دکمه از راه سرور برای Gemini فرستاده می‌شود.';
  String aiHeard(String h) => ja ? 'AIが聞き取った文：$h' : 'هوش مصنوعی شنید: $h';
  String get aiOffline => ja ? 'インターネットにつながっていません。AIのフィードバックはオンラインのときだけです。' : 'اینترنت وصل نیست؛ بازخورد هوش مصنوعی فقط با اینترنت کار می‌کند.';
  String get aiQuota => ja ? '今日のAI利用上限《りようじょうげん》に達《たっ》しました。端末《たんまつ》のチェックはそのまま使えます。' : 'سهمیه‌ی امروز هوش مصنوعی تمام شد؛ بررسی روی گوشی همچنان کار می‌کند.';
  String get aiOld => ja ? 'サーバーが古いため、AIのフィードバックはまだ使えません。' : 'سرور قدیمی است؛ بازخورد هوش مصنوعی هنوز در دسترس نیست.';
  String get aiFailed => ja ? 'AIのフィードバックを作れませんでした。' : 'بازخورد هوش مصنوعی آماده نشد.';
  String get limitsTitle => ja ? 'このチェックでわかること・わからないこと' : 'این بررسی چه چیزی را می‌فهمد و چه چیزی را نه';
  String get limits => targetLang == 'ja'
      ? (ja
          ? '・音：端末《たんまつ》の音声認識が書いた文を拍《はく》に分けてくらべます。認識は言葉単位なので、前後から言葉を当てて小さなまちがいが消えることがあります。\n・長さ：お手本（端末のVOICEVOX）と録音をDTWで合わせ、のばす音・小さい「っ」・「ん」が1拍分あるかを見ます。\n・高さ：声の高さ（F0、YIN法）を測り、アクセントの上がり下がりと合っているかを見ます。かすれ声やささやき声では高さがずれることがあります。\n・静かな所で、マイクに近すぎない所で言ってください。'
          : '• صداها: جمله‌ای که تشخیص گفتار گوشی نوشته به مورا تقسیم و مقایسه می‌شود. تشخیص گفتار «واژه» می‌نویسد، پس گاهی اشتباه کوچک را از روی بقیه‌ی جمله حدس می‌زند و پنهان می‌کند.\n• کشش: ضبط شما با نمونه‌ی VOICEVOX روی گوشی هم‌تراز (DTW) می‌شود و طول هر مورا، به‌خصوص واکه‌ی کشیده، «っ» و «ん»، سنجیده می‌شود.\n• زیروبمی: زیروبمی صدا (F0 با روش YIN) اندازه گرفته و با بالا و پایین رفتن لهجه‌ی ژاپنی مقایسه می‌شود. با صدای گرفته یا پچ‌پچ ممکن است اشتباه شود.\n• در جای ساکت و نه خیلی نزدیک میکروفون بگو.')
      : (ja
          ? '・音：音声認識が書いた文を文字ごとにくらべます。ペルシア語は短い母音《ぼいん》（a・e・o）とエザーフェを文字で書かないので、そこは音のチェックではわかりません（長さ・高さとAIで見ます）。\n・ق と غ は今の標準《ひょうじゅん》ペルシア語ではほぼ同じ音なので、まちがいにしません。\n・長さ：お手本（端末のPiper）を音の切れ目で区切って、録音とDTWで合わせてくらべます（文字ごとの時間はわかりません）。\n・高さ・強さ：声の高さと強さの線をくらべ、いちばん強く言う所（アクセント）が合っているかを見ます。'
          : '• صداها: جمله‌ای که تشخیص گفتار نوشته حرف به حرف مقایسه می‌شود. واکه‌های کوتاه (اَ، اِ، اُ) و کسره‌ی اضافه نوشته نمی‌شوند، پس از این راه دیده نمی‌شوند (کشش، زیروبمی و هوش مصنوعی آن‌ها را می‌سنجند).\n• «ق» و «غ» در فارسی معیار امروز تقریباً یک صدا هستند، پس اشتباه حساب نمی‌شوند.\n• کشش: نمونه‌ی Piper روی گوشی در جاهای کم‌صدا تکه‌تکه و با ضبط شما هم‌تراز می‌شود (زمان هر حرف معلوم نیست).\n• زیروبمی و تکیه: خط زیروبمی و بلندی صدا مقایسه و بررسی می‌شود که پررنگ‌ترین جای جمله (تکیه) درست باشد.');
  String partFlagLength(PartTiming p, int i) {
    final what = targetLang == 'ja' ? '«${p.label}»' : (ja ? '${i + 1}番目の部分' : 'تکه‌ی ${faDigitsAlways(i + 1)}');
    final short = p.ratio < 1;
    final kind = switch (p.kind) {
      'long' => ja ? 'のばす音' : 'واکه‌ی کشیده',
      'sokuon' => ja ? '小さい「っ」' : '«っ» کوچک',
      'n' => ja ? '「ん」' : '«ん»',
      _ => '',
    };
    if (ja) return '$what${kind.isEmpty ? '' : '（$kind）'}：${short ? '短すぎます。1拍《はく》分しっかりのばして・とめてください。' : '長すぎます。のばさずに短く言ってください。'}';
    return '$what${kind.isEmpty ? '' : ' ($kind)'}: ${short ? 'خیلی کوتاه بود؛ یک مورای کامل نگهش دار.' : 'خیلی کشیده شد؛ کوتاه بگو.'}'
        .replaceAll('یک مورای کامل نگهش دار.', targetLang == 'ja' ? 'یک مورای کامل نگهش دار.' : 'به اندازه‌ی نمونه نگهش دار.');
  }

  String partFlagPitch(PartTiming p, PartTiming? prev) {
    final up = p.refDir == 1;
    final at = prev == null ? '«${p.label}»' : '«${prev.label}» → «${p.label}»';
    final said = switch (p.userDir) { 1 => ja ? '上がりました' : 'بالا رفت', -1 => ja ? '下がりました' : 'پایین رفت', _ => ja ? '同じ高さでした' : 'هم‌سطح ماند' };
    if (ja) return '$at：お手本は${up ? '上がります' : '下がります'}が、あなたの声は$said。';
    return '$at: در نمونه ${up ? 'بالا می‌رود' : 'پایین می‌آید'} ولی صدای شما $said.';
  }

  String partFlagVoicing(PartTiming p) => ja ? '«${p.label}»：ここの母音《ぼいん》はふつう声を出さずに（ささやくように）言います。' : '«${p.label}»: واکه‌ی این مورا معمولاً بی‌صدا (مثل پچ‌پچ) گفته می‌شود.';
  String partFlagStress(int i) => ja ? '${i + 1}番目の部分：お手本ではここをいちばん強く言いますが、あなたの声ではそうなっていません。' : 'تکه‌ی ${faDigitsAlways(i + 1)}: در نمونه این‌جا پررنگ‌ترین (تکیه‌دار) است ولی در صدای شما نه.';
  String cellNote(SoundCell c) {
    final t = c.target, h = c.heard;
    if (targetLang == 'ja') {
      final kind = switch (c.kind) {
        'long' => ja ? '（のばす音）' : ' (واکه‌ی کشیده)',
        'sokuon' => ja ? '（小さい「っ」：1拍の間《ま》）' : ' («っ»: یک مورا مکث)',
        'n' => ja ? '（「ん」も1拍）' : ' («ん» هم یک مورا است)',
        _ => '',
      };
      return switch (c.status) {
        CellStatus.wrong => ja ? '「$t」が「$h」に聞こえました$kind' : '«$t» مثل «$h» شنیده شد$kind',
        CellStatus.missing => ja ? '「$t」が聞こえませんでした$kind' : '«$t» شنیده نشد$kind',
        CellStatus.extra => ja ? '「$h」がよけいに聞こえました' : '«$h» اضافه شنیده شد',
        CellStatus.ok => '',
      };
    }
    final kind = switch (c.kind) {
      'long_vowel' => ja ? '（長い母音《ぼいん》）' : ' (واکه‌ی بلند)',
      'kh' => ja ? '（خ：のどの奥《おく》でこする音）' : ' (خ: صدای سایشی ته گلو)',
      _ => '',
    };
    return switch (c.status) {
      CellStatus.wrong => ja ? '「$t」が「$h」に聞こえました$kind' : '«$t» مثل «$h» شنیده شد$kind',
      CellStatus.missing => ja ? '「$t」が聞こえませんでした$kind' : '«$t» شنیده نشد$kind',
      CellStatus.extra => ja ? '「$h」がよけいに聞こえました' : '«$h» اضافه شنیده شد',
      CellStatus.ok => '',
    };
  }
}

// ------------------------------------------------------------------------------------------------ screen

void openPronLab(BuildContext context, SpeechUnit u, {PronDeps? deps}) {
  final ja = AppSide.of(context) == AppSide.ja;
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PronLabScreen(unit: u, jaSide: ja, deps: deps)));
}

class PronLabScreen extends StatefulWidget {
  const PronLabScreen({super.key, required this.unit, required this.jaSide, this.deps, this.initialResult, this.onResult});
  final SpeechUnit unit;

  /// Called with each finished result (the Academy's pronunciation exercise scores the take with it).
  final ValueChanged<PronResult>? onResult;
  final bool jaSide;
  final PronDeps? deps;
  /// Screenshots/tests: show a finished result.
  final PronResult? initialResult;
  @override
  State<PronLabScreen> createState() => _PronLabScreenState();
}

enum _Phase { idle, recording, analysing, done }

class _PronLabScreenState extends State<PronLabScreen> {
  late final PronDeps d = widget.deps ?? PronDeps();
  late final _PT t = _PT(widget.jaSide, widget.unit.lang);
  late final AssistantReader _reader = d.reader ?? AssistantReader();
  _Phase _phase = _Phase.idle;
  PronResult? _res;
  String? _takePath;
  Uint8List? _takeWav;
  ReferenceAudio? _ref, _refSlow;
  String? _msg;
  bool _aiBusy = false;
  Map<String, dynamic>? _ai;
  String? _aiError;
  Timer? _cap;

  String get lang => widget.unit.lang;

  @override
  void initState() {
    super.initState();
    if (widget.initialResult != null) {
      _res = widget.initialResult;
      _phase = _Phase.done;
      _takePath = 'take.wav';
    }
  }

  @override
  void dispose() {
    _cap?.cancel();
    unawaited(d.player.stop());
    super.dispose();
  }

  Future<ReferenceAudio> _reference(double rate) => (d.reference ?? (String x, String l, double r) => VoiceService.I.referenceAudio(x, l, rate: r))(widget.unit.speak, lang, rate);

  Future<void> _play(double rate) async {
    // the measured on-device reference when there is one, else the app's normal voice at that speed
    try {
      final r = rate == 1.0 ? (_ref ??= await _reference(1.0)) : (_refSlow ??= await _reference(rate));
      await d.player.playBytes(r.wav);
    } catch (_) {
      await _reader.say(widget.unit, rate: rate == 1.0 ? null : rate);
    }
  }

  Future<String> _tmp() async => d.tempDir != null ? d.tempDir!() : (await getTemporaryDirectory()).path;

  Future<void> _toggleRecord() async {
    if (_phase == _Phase.recording) return _stopRecord();
    await d.player.stop();
    await _reader.stop();
    try {
      if (!await d.recorder.hasPermission()) {
        setState(() => _msg = t.noMic);
        return;
      }
      final path = p.join(await _tmp(), 'cn_pron_${DateTime.now().millisecondsSinceEpoch}.wav');
      await d.recorder.start(path);
      setState(() {
        _phase = _Phase.recording;
        _msg = null;
        _ai = null;
        _aiError = null;
      });
      _cap?.cancel();
      _cap = Timer(const Duration(seconds: 15), () {
        if (_phase == _Phase.recording) _stopRecord();
      });
    } catch (e) {
      setState(() => _msg = t.desktopNoRec);
    }
  }

  Future<void> _stopRecord() async {
    _cap?.cancel();
    final path = await d.recorder.stop();
    if (!mounted) return;
    if (path == null) {
      setState(() => _phase = _Phase.idle);
      return;
    }
    setState(() {
      _phase = _Phase.analysing;
      _takePath = path;
    });
    await _analyse(path);
  }

  Future<void> _analyse(String path) async {
    Uint8List wav;
    try {
      wav = await File(path).readAsBytes();
    } catch (_) {
      setState(() {
        _phase = _Phase.idle;
        _msg = t.tooQuiet;
      });
      return;
    }
    _takeWav = wav;
    final pcm = decodeWav(wav);
    if (pcm.samples.length < pcm.sampleRate * 0.3 || rms(pcm.samples) < 0.003) {
      setState(() {
        _phase = _Phase.idle;
        _msg = t.tooQuiet;
      });
      return;
    }
    // 1) the reference (on-device only) and its accent
    String? refNote;
    try {
      _ref ??= await _reference(1.0);
    } on ReferenceUnavailable catch (e) {
      refNote = e.message;
    } catch (e) {
      refNote = '$e';
    }
    // 2) what the recognizer heard (the same take on Android 13+)
    final stt = await d.fileStt.recognize(path, lang);
    final res = await _build(stt, refNote);
    if (!mounted) return;
    setState(() {
      _res = res;
      _phase = _Phase.done;
    });
    widget.onResult?.call(res);
  }

  Future<PronResult> _build(SttResult stt, String? refNote, {AcousticResult? keepAcoustic}) async {
    String? sttNote;
    String? heard;
    var cells = <SoundCell>[];
    var unknown = false;
    if (stt.outcome == SttOutcome.text && stt.text.trim().isNotEmpty) {
      heard = stt.text.trim();
      if (lang == 'ja') {
        final readingOf = d.readingOf ?? dictionaryMoras;
        final target = _ref != null && _ref!.moras.isNotEmpty ? kanaMoras(_ref!.moras.map((m) => m.$1).join()) : await readingOf(widget.unit.speak);
        final got = await readingOf(heard);
        if (target == null || got == null) {
          unknown = true;
        }
        if (target != null) cells = japaneseSounds(target, got ?? kanaMoras(heard));
      } else {
        cells = persianSounds(widget.unit.speak, heard);
      }
    } else {
      sttNote = switch (stt.outcome) {
        SttOutcome.unavailable => stt.error == 'unsupported' ? t.sttFileOld : t.sttNone,
        SttOutcome.cancelled => t.sttNoMatch,
        SttOutcome.noPermission => t.noMic,
        _ => t.sttError(stt.error ?? ''),
      };
    }
    AcousticResult? ac = keepAcoustic;
    if (ac == null && _ref != null && _takeWav != null) {
      List<bool>? high;
      Set<int> dev = const {};
      if (lang == 'ja') {
        try {
          final a = await (d.accentOf ?? deviceAccent)(widget.unit.speak);
          if (a != null && a.$1.length == _ref!.moras.length) (high, dev) = (a.$1, a.$2);
        } catch (_) {}
      }
      try {
        ac = await compareWavs(_ref!.wav, _takeWav!, lang, refMoras: _ref!.moras, accentHigh: high, devoiced: dev, isolate: !kIsWeb && d.reference == null);
      } catch (e) {
        refNote = '$e';
      }
    }
    return PronResult(cells: cells, heard: heard, acoustic: ac, sounds: cells.isEmpty ? null : soundsScore(cells), refNote: refNote, sttNote: sttNote, readingUnknown: unknown);
  }

  Future<void> _secondTake() async {
    final r = await d.liveStt.listen(lang);
    if (!mounted) return;
    final res = await _build(r, _res?.refNote, keepAcoustic: _res?.acoustic);
    if (mounted) setState(() => _res = res);
    if (mounted) widget.onResult?.call(res);
  }

  Future<void> _askAi() async {
    final api = d.api ?? (AppServices.isReady && AppServices.I.api is PronFeedbackApi ? AppServices.I.api as PronFeedbackApi : null);
    final online = d.online?.call() ?? (!AppServices.isReady || AppServices.I.connectivity.deviceOnline);
    if (!online) return setState(() => _aiError = t.aiOffline);
    if (api == null || _takeWav == null) return setState(() => _aiError = t.aiFailed);
    setState(() {
      _aiBusy = true;
      _aiError = null;
    });
    try {
      final j = await api.pronFeedback({'target': widget.unit.speak, 'lang': lang, 'side': widget.jaSide ? 'ja' : 'fa', 'audio': {'mime': 'audio/wav', 'data': base64Encode(_takeWav!)}});
      if (mounted) setState(() => _ai = j);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _aiError = switch (e.kind) {
              ApiErrorKind.offline => t.aiOffline,
              ApiErrorKind.quotaExhausted => t.aiQuota,
              ApiErrorKind.serverOutdated => t.aiOld,
              _ when e.httpStatus == 404 => t.aiOld,
              _ => t.aiFailed,
            });
      }
    } catch (_) {
      if (mounted) setState(() => _aiError = t.aiFailed);
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  // ---------------------------------------------------------------------------------------------- ui

  Widget _txt(String s, {double size = 14, FontWeight w = FontWeight.w400, Color? c, TextAlign? align, Key? key}) => t.ja
      ? RubyLabel(s, key: key, textAlign: align, style: JaText.style(size: size, weight: w, color: c ?? CN.text).copyWith(height: 1.5))
      : BidiText(s, key: key, textAlign: align, direction: TextDirection.rtl, style: TextStyle(fontSize: size, fontWeight: w, color: c ?? CN.text, height: 1.6));

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: t.ja ? TextDirection.ltr : TextDirection.rtl,
      child: Scaffold(
        key: const Key('pron-lab'),
        appBar: AppBar(title: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: t.ja ? RubyLabel(t.title, style: JaText.style(size: 18, weight: FontWeight.w800, color: CN.text)) : Text(t.title)),
          const SizedBox(width: 8),
          FeatureNewBadge(ja: t.ja),
        ])),
        body: SingleChildScrollView(
          // a short page: everything is built at once (results are read and tested as a whole)
          padding: cnPagePadding(context, top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _targetCard(),
            const SizedBox(height: 12),
            _recordRow(),
            if (_msg != null) Padding(padding: const EdgeInsets.only(top: 8), child: _txt(_msg!, size: 13, c: CN.warning, key: const Key('pron-msg'))),
            if (_phase == _Phase.analysing)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  _txt(t.analysing, size: 13, c: CN.textDim),
                ]),
              ),
            if (_res != null && _phase == _Phase.done) ...[
              const SizedBox(height: 12),
              _scores(_res!),
              const SizedBox(height: 12),
              _soundsCard(_res!),
              if (_res!.acoustic != null) ...[const SizedBox(height: 12), _pitchCard(_res!.acoustic!)],
              const SizedBox(height: 12),
              _flagsCard(_res!),
              const SizedBox(height: 12),
              _aiCard(),
            ],
            const SizedBox(height: 12),
            _limitsCard(),
            const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }

  Widget _card({required Widget child, Key? key}) => Container(
        key: key,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.border)),
        child: child,
      );

  Widget _targetCard() {
    final u = widget.unit;
    final textW = u.lang == 'ja'
        ? Directionality(textDirection: TextDirection.ltr, child: RubyLabel(u.display, style: JaText.style(size: 22, weight: FontWeight.w700, color: CN.text)))
        : BidiText(u.display, direction: TextDirection.rtl, style: TextStyle(fontFamily: CN.faFont, fontSize: 22, fontWeight: FontWeight.w700, color: CN.text, height: 1.6));
    return _card(
      key: const Key('pron-target'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: u.lang == 'ja' ? Alignment.centerLeft : Alignment.centerRight, child: textW),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(key: const Key('pron-listen'), onPressed: () => _play(1.0), icon: const Icon(Icons.volume_up_rounded, size: 18), label: _txt(t.listen, size: 13, w: FontWeight.w700)),
          OutlinedButton.icon(key: const Key('pron-slow'), onPressed: () => _play(0.75), icon: const Icon(Icons.slow_motion_video_rounded, size: 18), label: _txt(t.slow, size: 13, w: FontWeight.w700)),
          if (_takePath != null && _phase == _Phase.done)
            OutlinedButton.icon(key: const Key('pron-mine'), onPressed: () => d.player.playFile(_takePath!), icon: const Icon(Icons.person_rounded, size: 18), label: _txt(t.myTake, size: 13, w: FontWeight.w700)),
        ]),
      ]),
    );
  }

  Widget _recordRow() {
    final rec = _phase == _Phase.recording;
    return Column(children: [
      FilledButton.icon(
        key: const Key('pron-record'),
        style: FilledButton.styleFrom(backgroundColor: rec ? CN.error : CN.primary, minimumSize: const Size.fromHeight(52)),
        onPressed: _phase == _Phase.analysing ? null : _toggleRecord,
        icon: Icon(rec ? Icons.stop_rounded : Icons.mic_rounded),
        label: _txt(rec ? t.stopRec : (_phase == _Phase.done ? t.again : t.record), size: 15, w: FontWeight.w800, c: CN.onPrimary),
      ),
      if (rec) Padding(padding: const EdgeInsets.only(top: 6), child: _txt(t.recording, size: 12.5, c: CN.textDim, align: TextAlign.center)),
    ]);
  }

  Color _scoreColor(double? v) => v == null ? CN.textFaint : (v >= 80 ? CN.success : (v >= 55 ? CN.warning : CN.error));

  String _n(double v) => t.ja ? '${v.round()}' : faDigitsAlways(v.round());

  Widget _scores(PronResult r) {
    Widget chip(String label, double? v, String key) => Expanded(
          child: Container(
            key: Key('pron-score-$key'),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            decoration: BoxDecoration(color: _scoreColor(v).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: _scoreColor(v).withValues(alpha: 0.5))),
            child: Column(children: [
              _txt(label, size: 12, c: CN.textDim, align: TextAlign.center),
              const SizedBox(height: 2),
              v == null ? _txt(t.notMeasured, size: 11.5, c: CN.textFaint, align: TextAlign.center) : Text(_n(v), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _scoreColor(v))),
            ]),
          ),
        );
    final o = r.overall;
    return _card(
      key: const Key('pron-scores'),
      child: Column(children: [
        Row(children: [
          _txt(t.overall, size: 15, w: FontWeight.w800),
          const Spacer(),
          Text(o == null ? '—' : _n(o), key: const Key('pron-overall'), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: _scoreColor(o))),
          Text(t.ja ? ' / 100' : ' / ۱۰۰', style: TextStyle(fontSize: 13, color: CN.textDim)),
        ]),
        const SizedBox(height: 8),
        Row(children: [chip(t.sounds, r.sounds, 'sounds'), const SizedBox(width: 6), chip(t.length, r.length, 'length'), const SizedBox(width: 6), chip(t.pitch, r.pitch, 'pitch')]),
      ]),
    );
  }

  Widget _soundsCard(PronResult r) {
    Color c(CellStatus s) => switch (s) { CellStatus.ok => CN.success, CellStatus.wrong => CN.error, CellStatus.missing => CN.error, CellStatus.extra => CN.textDim };
    final isJa = lang == 'ja';
    final cellStyle = isJa ? JaText.style(size: 17, weight: FontWeight.w700, color: CN.text) : TextStyle(fontFamily: CN.faFont, fontSize: 18, fontWeight: FontWeight.w700, color: CN.text);
    return _card(
      key: const Key('pron-sounds'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _txt(t.soundsTitle, size: 14, w: FontWeight.w800),
        if (r.heard != null) ...[
          const SizedBox(height: 6),
          _txt(t.heardTitle, size: 12, c: CN.textDim),
          Align(
            alignment: isJa ? Alignment.centerLeft : Alignment.centerRight,
            child: Text(r.heard!, key: const Key('pron-heard'), textDirection: isJa ? TextDirection.ltr : TextDirection.rtl, style: cellStyle.copyWith(fontSize: 16, fontWeight: FontWeight.w500)),
          ),
        ],
        if (r.cells.isNotEmpty) ...[
          const SizedBox(height: 8),
          Directionality(
            textDirection: isJa ? TextDirection.ltr : TextDirection.rtl,
            child: Wrap(spacing: 4, runSpacing: 6, children: [
              for (final cell in r.cells)
                Container(
                  constraints: const BoxConstraints(minWidth: 30),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                  decoration: BoxDecoration(
                    color: c(cell.status).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c(cell.status).withValues(alpha: 0.7), width: cell.status == CellStatus.ok ? 1 : 2),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(cell.status == CellStatus.extra ? cell.heard : cell.target, style: cellStyle.copyWith(color: cell.status == CellStatus.extra ? CN.textFaint : null)),
                    // what happened to this mora / letter
                    switch (cell.status) {
                      CellStatus.ok => Icon(Icons.check_rounded, size: 13, color: c(cell.status)),
                      CellStatus.wrong => Text(cell.heard, style: cellStyle.copyWith(fontSize: 12, color: c(cell.status))),
                      CellStatus.missing => Icon(Icons.close_rounded, size: 13, color: c(cell.status)),
                      CellStatus.extra => Icon(Icons.add_rounded, size: 13, color: c(cell.status)),
                    },
                  ]),
                ),
            ]),
          ),
        ],
        if (r.sttNote != null) ...[
          const SizedBox(height: 8),
          _txt(r.sttNote!, size: 12.5, c: CN.textDim, key: const Key('pron-stt-note')),
          if (r.sttNote == t.sttFileOld)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(key: const Key('pron-second-take'), onPressed: _secondTake, icon: const Icon(Icons.mic_none_rounded, size: 18), label: _txt(t.secondTake, size: 13, w: FontWeight.w700, c: CN.accentText)),
            ),
        ],
        if (r.readingUnknown) ...[const SizedBox(height: 6), _txt(t.readingUnknown, size: 12, c: CN.textDim)],
      ]),
    );
  }

  Widget _pitchCard(AcousticResult a) {
    final labels = lang == 'ja' ? [for (final p in a.parts) (p.refStart, p.refEnd, p.label)] : const <(int, int, String)>[];
    final bands = [for (final p in a.parts) if (p.pitchFlag || p.lengthFlag || p.voicingFlag || p.stressFlag) (p.refStart, p.refEnd)];
    return _card(
      key: const Key('pron-pitch'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _txt(t.pitchTitle, size: 14, w: FontWeight.w800),
        const SizedBox(height: 8),
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            height: 130,
            child: CustomPaint(painter: PitchLinesPainter(ref: a.refCurve, user: a.userCurve, bands: bands, labels: labels, refColor: CN.accent, userColor: CN.primary, bandColor: CN.error, textColor: CN.text, jaFont: CN.jaFont)),
          ),
        ),
      ]),
    );
  }

  Widget _flagsCard(PronResult r) {
    final lines = <String>[];
    for (final c in r.cells) {
      if (c.status != CellStatus.ok) lines.add(t.cellNote(c));
    }
    final a = r.acoustic;
    if (a != null) {
      for (var i = 0; i < a.parts.length; i++) {
        final pt = a.parts[i];
        if (pt.lengthFlag) lines.add(t.partFlagLength(pt, i));
        if (pt.pitchFlag && lang == 'ja') lines.add(t.partFlagPitch(pt, i > 0 ? a.parts[i - 1] : null));
        if (pt.voicingFlag) lines.add(t.partFlagVoicing(pt));
        if (pt.stressFlag) lines.add(t.partFlagStress(i));
      }
    }
    return _card(
      key: const Key('pron-flags'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _txt(t.flagsTitle, size: 14, w: FontWeight.w800),
        const SizedBox(height: 6),
        if (lines.isEmpty && (r.cells.isNotEmpty || a != null)) _txt(t.noFlags, size: 13, c: CN.success),
        for (final l in lines.take(12))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 4), child: Icon(Icons.circle, size: 7, color: CN.warning)),
              const SizedBox(width: 8),
              Expanded(child: _txt(l, size: 13)),
            ]),
          ),
        if (r.refNote != null) ...[const SizedBox(height: 4), _txt(r.refNote!, size: 12.5, c: CN.textDim, key: const Key('pron-ref-note'))],
      ]),
    );
  }

  Widget _aiCard() {
    final ai = _ai;
    return _card(
      key: const Key('pron-ai'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.auto_awesome_rounded, size: 17, color: CN.warning),
          const SizedBox(width: 6),
          Expanded(child: _txt(ai == null ? t.ai : t.aiLabel, size: 13.5, w: FontWeight.w800, c: ai == null ? CN.text : CN.warning, key: const Key('pron-ai-label'))),
        ]),
        if (ai == null) ...[
          const SizedBox(height: 4),
          _txt(t.aiNote, size: 12, c: CN.textDim),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('pron-ai-ask'),
              onPressed: _aiBusy ? null : _askAi,
              icon: _aiBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome_outlined, size: 18),
              label: _txt(t.aiAsk, size: 13, w: FontWeight.w700),
            ),
          ),
        ] else ...[
          if ((ai['heard'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: _txt(t.aiHeard(ai['heard'] as String), size: 12.5, c: CN.textDim)),
          if ((ai['summary'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: _txt(ai['summary'] as String, size: 13.5)),
          for (final tip in (ai['tips'] as List? ?? const []))
            if (tip is Map)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.tips_and_updates_outlined, size: 15, color: CN.accentText)),
                  const SizedBox(width: 6),
                  Expanded(child: _txt('${tip['text']}', size: 13)),
                ]),
              ),
          if (ai['overall'] is num) Padding(padding: const EdgeInsets.only(top: 6), child: _txt('${t.ja ? 'AIの点数' : 'امتیاز هوش مصنوعی'}: ${_n((ai['overall'] as num).toDouble())}', size: 12.5, c: CN.textDim)),
        ],
        if (_aiError != null) Padding(padding: const EdgeInsets.only(top: 6), child: _txt(_aiError!, size: 12.5, c: CN.warning, key: const Key('pron-ai-error'))),
      ]),
    );
  }

  Widget _limitsCard() => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Material(
          color: CN.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: const Key('pron-limits'),
            leading: Icon(Icons.info_outline_rounded, color: CN.textDim),
            title: _txt(t.limitsTitle, size: 13, w: FontWeight.w700),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            children: [_txt(t.limits, size: 12.5, c: CN.textDim)],
          ),
        ),
      );
}

/// Two pitch lines on the reference time axis (semitones; gaps where unvoiced), flagged parts as bands, and the
/// reference moras under them.
class PitchLinesPainter extends CustomPainter {
  PitchLinesPainter({required this.ref, required this.user, required this.bands, required this.labels, required this.refColor, required this.userColor, required this.bandColor, required this.textColor, required this.jaFont});
  final List<double> ref, user;
  final List<(int, int)> bands;
  final List<(int, int, String)> labels;
  final Color refColor, userColor, bandColor, textColor;
  final String jaFont;

  @override
  void paint(Canvas canvas, Size size) {
    final n = ref.length;
    if (n < 2) return;
    final labelH = labels.isEmpty ? 0.0 : 20.0;
    final h = size.height - labelH;
    final all = [...ref, ...user].where((v) => !v.isNaN).toList();
    if (all.isEmpty) return;
    final lo = math.min(all.reduce(math.min), -3.0), hi = math.max(all.reduce(math.max), 3.0);
    double x(int i) => size.width * i / (n - 1);
    double y(double st) => 6 + (hi - st) / (hi - lo) * (h - 12);
    for (final (a, b) in bands) {
      canvas.drawRect(Rect.fromLTRB(x(a), 0, x(math.min(b, n - 1)), h), Paint()..color = bandColor.withValues(alpha: 0.14));
    }
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), Paint()..color = textColor.withValues(alpha: 0.12));
    void line(List<double> v, Color c, {bool dashed = false}) {
      final paint = Paint()
        ..color = c
        ..strokeWidth = dashed ? 2.2 : 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      Offset? prev;
      for (var i = 0; i < v.length && i < n; i++) {
        if (v[i].isNaN) {
          prev = null;
          continue;
        }
        final pt = Offset(x(i), y(v[i]));
        if (prev != null && (!dashed || i % 4 < 2)) canvas.drawLine(prev, pt, paint);
        prev = pt;
      }
    }

    line(ref, refColor);
    line(user, userColor, dashed: true);
    for (final (a, b, s) in labels) {
      if (s.isEmpty) continue;
      final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(fontFamily: jaFont, fontSize: 11, color: textColor)), textDirection: TextDirection.ltr)..layout();
      final cx = (x(a) + x(math.min(b, n - 1))) / 2 - tp.width / 2;
      tp.paint(canvas, Offset(cx.clamp(0, size.width - tp.width), h + 3));
    }
  }

  @override
  bool shouldRepaint(PitchLinesPainter o) => o.ref != ref || o.user != user || o.bands != bands;
}
