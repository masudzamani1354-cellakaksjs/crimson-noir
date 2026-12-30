// Persian voices: what exists, what is free, and the user's choice.
//
// Engines (one per utterance; the engine's name is in every cache key and shown on the play button):
//  • piper  — OFFLINE, free and unlimited: Piper fa_IR voices run on the phone with sherpa-onnx (downloaded in
//             «بسته‌های دانلودی»). Neutral only: these models have one speaking style.
//  • edge   — ONLINE, free (unofficial Microsoft Edge read-aloud, through our server): fa-IR Dilara / Farid.
//             Neutral only: the endpoint refuses SSML styles for fa-IR (closed with code 1007, tested 2026-12-27).
//  • gemini — ONLINE, the only source with REAL emotions in Persian (natural-language style prompt). Free tier is
//             SMALL (gemini-3.8-flash-tts: 3 requests/minute, 10/day per project, from the API's own error,
//             2026-12-27; Flash-Lite TTS is the default here), so results are cached on the phone and on the
//             server, and a quota error is said in Persian. Never called «unlimited».
// The emotions listed are the ones that changed the delivery measurably in Persian (loudness, pitch, voicing,
// tempo vs. the neutral read; tools/fa_voice/EVIDENCE.md). No emotion is imitated with pitch/speed effects.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/platform/desktop.dart';
import '../../core/mode/app_side.dart';

enum FaEngine { auto, piper, edge, gemini }

extension FaEngineX on FaEngine {
  String get id => name;
  String get fa => switch (this) {
        FaEngine.auto => tr('خودکار — پیشنهادی (با اینترنت صدای ایرانی و طبیعی دلارا/فرید، بی‌اینترنت صدای آفلاین Piper)', '自動 — おすすめ（ネットありはイランの自然な声ディラーラ／ファリド、ネットなしはオフラインの Piper）'),
        FaEngine.piper => trp('فقط صدای آفلاین Piper $onDeviceFa (رباتیک‌تر و کمتر واضح، حتی با اینترنت؛ نامحدود)', '端末《たんまつ》のオフラインの声 Piper だけ（機械的で聞き取りにくめ。ネットがあっても使う・無制限）'),
        FaEngine.edge => tr('Edge آنلاین — صدای ایرانی (تهرانی) طبیعی و واضح (رایگان)', 'Edge オンライン — イラン（テヘラン）の自然で聞き取りやすい声（無料）'),
        FaEngine.gemini => tr('Gemini آنلاین — طبیعی‌ترین، با احساس (سهمیهٔ روزانهٔ کم؛ اگر تمام شود Edge می‌خواند)', 'Gemini オンライン — いちばん自然・気持ちつき（1日の回数は少なめ。なくなったら Edge で読みます）'),
      };
}

class PiperVoice {
  const PiperVoice({required this.id, required String nameFa, required this.gender, required this.archive, required this.model, required this.bytes, required this.sha256, required String licenseFa, required String noteFa})
      : _nameFa = nameFa,
        _licenseFa = licenseFa,
        _noteFa = noteFa;
  final String id;
  final String _nameFa, _licenseFa, _noteFa;

  /// Texts in the side's language (the Japanese side keeps the Persian name and adds it in katakana).
  String get nameFa => loc(_nameFa);
  String get licenseFa => loc(_licenseFa);
  String get noteFa => loc(_noteFa);
  final String gender; // 'm' | 'f'
  /// sherpa-onnx release archive (tar.bz2) with the model, tokens.txt and espeak-ng-data.
  final String archive;
  /// Model file inside the archive's top folder.
  final String model;
  final int bytes;
  final String sha256;
  String get url => 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$archive.tar.bz2';
  String get packId => 'voice-offline-fa-$id';
}

/// Piper Persian voices with a CC0 dataset (model cards checked 2026-12-27). Order = default order: Haaniye first
/// (clearest in our checks: Whisper transcripts of its output match the sentence best), Amir last (misreads words;
/// it is never picked automatically — only when the user chooses it). Not offered: fa_IR-gyro (license
/// "see URL", unclear) and fa_IR-magnoliasis (dataset has NO license). sha256 = GitHub release digest.
const List<PiperVoice> kPiperFaVoices = [
  PiperVoice(
    id: 'haaniye',
    nameFa: 'هانیه (زن)',
    gender: 'f',
    archive: 'vits-piper-fa-haaniye_low',
    model: 'fa-haaniye_low.onnx',
    bytes: 67092634,
    sha256: '0a329e886eff1d0b4ec0b503a36fd7d8ce218c2ab7e69c068a02ebc039c6eaa1',
    licenseFa: 'CC0 (Mycroft mimic3-voices)',
    noteFa: 'صدای زن، دقیق‌ترین تلفظ آفلاین (پیشنهادی)',
  ),
  PiperVoice(
    id: 'ganji',
    nameFa: 'گنجی (مرد)',
    gender: 'm',
    archive: 'vits-piper-fa_IR-ganji-medium',
    model: 'fa_IR-ganji-medium.onnx',
    bytes: 67186157,
    sha256: '6eae2acccd1b4460159fa5acdad4bb5d2df6d64d8da3e4029dbdff4db14e7a7a',
    licenseFa: 'داده: CC0 (datacula)؛ مدل: Piper',
    noteFa: 'صدای مرد بم‌تر',
  ),
  PiperVoice(
    id: 'amir',
    nameFa: 'امیر (مرد)',
    gender: 'm',
    archive: 'vits-piper-fa_IR-amir-medium',
    model: 'fa_IR-amir-medium.onnx',
    bytes: 67180373,
    sha256: '46af65c1cdd86ec300db3998f2bf31a68d9e38da930c0655c1ff6f610e84f864',
    licenseFa: 'داده: CC0 (datacula)؛ مدل: Piper',
    noteFa: 'صدای مرد؛ بعضی کلمه‌ها را اشتباه می‌خواند',
  ),
];

PiperVoice? piperVoiceById(String? id) {
  for (final v in kPiperFaVoices) {
    if (v.id == id) return v;
  }
  return null;
}

/// Piper voices of one gender for dialogue speakers: Haaniye (the accurate one in our listening checks), then Ganji,
/// then Amir (heard misreading words more often).
List<PiperVoice> faVoicesOfGender(String g) {
  const order = ['haaniye', 'ganji', 'amir'];
  return [for (final id in order) ?piperVoiceById(id)].where((v) => v.gender == g).toList();
}

class FaOnlineVoice {
  const FaOnlineVoice(this.id, this._nameFa, this.gender);
  final String id;
  final String _nameFa;

  /// The Persian name stays (it is the voice's name); the Japanese-speaker side adds it in katakana.
  String get nameFa => loc(_nameFa);
  final String gender;
}

const List<FaOnlineVoice> kEdgeFaVoices = [
  FaOnlineVoice('fa-IR-DilaraNeural', 'دلارا (زن، ایرانی)', 'f'),
  FaOnlineVoice('fa-IR-FaridNeural', 'فرید (مرد، ایرانی)', 'm'),
];

/// The only fa-IR voices of the Gemini voice library (GET /v1beta/voices, 2026-12-27).
const List<FaOnlineVoice> kGeminiFaVoices = [
  FaOnlineVoice('fa-ir-techagent-1', 'صدای زن (Gemini)', 'f'),
  FaOnlineVoice('fa-ir-csagent-1', 'صدای مرد (Gemini)', 'm'),
];

/// Emotions that audibly worked in Persian with Gemini TTS (style prompt), with the prompt sent.
const Map<String, String> kFaEmotionStyle = {
  'happy': 'happy, cheerful',
  'excited': 'very excited, energetic',
  'sad': 'sad, on the verge of tears',
  'angry': 'angry, shouting',
  'whisper': 'whispering',
  'scared': 'scared, trembling',
  'surprised': 'surprised',
  'tired': 'tired, sleepy',
  'shy': 'shy, hesitant, soft',
};

const Map<String, String> kFaEmotionFa = {
  'neutral': 'عادی',
  'happy': 'شاد',
  'excited': 'هیجان‌زده',
  'sad': 'غمگین',
  'angry': 'عصبانی',
  'whisper': 'نجوا',
  'scared': 'ترسیده',
  'surprised': 'متعجب',
  'tired': 'خسته',
  'shy': 'خجالتی',
};

/// Gemini model used for Persian emotion: Flash-Lite TTS (its free daily quota is the larger one of the two).
const String kFaGeminiModel = 'gemini-3.8-flash-lite-tts';

/// The user's Persian voice choice (saved).
class FaVoicePrefs extends ChangeNotifier {
  FaVoicePrefs._(this._sp);
  final SharedPreferences? _sp;

  static FaVoicePrefs? _instance;
  static Future<FaVoicePrefs> load() async {
    if (_instance != null) return _instance!;
    SharedPreferences? sp;
    try {
      sp = await SharedPreferences.getInstance();
    } catch (_) {}
    final prefs = _instance = FaVoicePrefs._(sp);
    prefs._migrate();
    return prefs;
  }

  /// One-time fix (2026-12-31, user report on build 35: «صدای فارسی افغانی/نامفهوم است»): «استفاده کن» after a
  /// Piper download used to switch the WHOLE Persian voice to the offline Piper engine for good, so every Persian
  /// sentence (AI tab, lessons, translator) was read by the robotic espeak-based voice even online. A saved
  /// engine «piper» is put back to «خودکار» once: online the Iranian Edge voice (Dilara/Farid) reads, offline the
  /// downloaded Piper voice still does. The user can pick Piper-only again in the voice settings.
  void _migrate() {
    if (_get('mig1231') == '1') return;
    if (_get('engine') == FaEngine.piper.name) {
      _mem['engine'] = FaEngine.auto.name;
      _sp?.setString('fa_voice.engine', FaEngine.auto.name);
    }
    _mem['mig1231'] = '1';
    _sp?.setString('fa_voice.mig1231', '1');
  }

  /// In-memory prefs (tests).
  @visibleForTesting
  factory FaVoicePrefs.memory() => FaVoicePrefs._(null);
  @visibleForTesting
  static set instance(FaVoicePrefs? p) => _instance = p;
  static FaVoicePrefs? get maybe => _instance;

  final Map<String, String> _mem = {};
  String? _get(String k) => _sp?.getString('fa_voice.$k') ?? _mem[k];
  void _set(String k, String v) {
    _mem[k] = v;
    _sp?.setString('fa_voice.$k', v);
    notifyListeners();
  }

  FaEngine get engine => FaEngine.values.firstWhere((e) => e.name == _get('engine'), orElse: () => FaEngine.auto);
  set engine(FaEngine e) => _set('engine', e.name);

  String get piperVoice => piperVoiceById(_get('piper'))?.id ?? kPiperFaVoices.first.id;

  /// True only when the user picked a Piper voice themselves (the default is Haaniye, never Amir).
  bool get piperVoiceChosen => piperVoiceById(_get('piper')) != null;
  set piperVoice(String v) => _set('piper', v);

  String get edgeVoice => kEdgeFaVoices.any((v) => v.id == _get('edge')) ? _get('edge')! : kEdgeFaVoices.first.id;
  set edgeVoice(String v) => _set('edge', v);

  String get geminiVoice => kGeminiFaVoices.any((v) => v.id == _get('gemini')) ? _get('gemini')! : kGeminiFaVoices.first.id;
  set geminiVoice(String v) => _set('gemini', v);

  /// 'neutral' or a key of [kFaEmotionStyle]. A real emotion is only spoken by Gemini.
  String get emotion => kFaEmotionStyle.containsKey(_get('emotion')) ? _get('emotion')! : 'neutral';
  set emotion(String e) => _set('emotion', kFaEmotionStyle.containsKey(e) ? e : 'neutral');
}

/// Device/server reachability for the automatic Persian engine (set at start-up from ConnectivityService; null in
/// tests = online).
bool Function()? faDeviceOnline;

/// The Piper voice the automatic choice uses: the user's own pick when they made one, else the first installed of
/// Haaniye → Ganji. Amir is used only when the user picked it (it misreads words). Null = none usable.
PiperVoice? autoPiperVoice(FaVoicePrefs p, Set<String> installed) {
  if (p.piperVoiceChosen && installed.contains(p.piperVoice)) return piperVoiceById(p.piperVoice);
  for (final id in const ['haaniye', 'ganji']) {
    if (installed.contains(id)) return piperVoiceById(id);
  }
  return null;
}

/// Which engine speaks the next Persian utterance. Decided BEFORE synthesis and kept for the whole utterance;
/// a failure is reported, never answered by another engine.
/// «خودکار»: online → Edge (Dilara/Farid, the most accurate free Persian voice); offline → Piper when a usable
/// voice is installed, else Edge (which then reports that there is no internet).
FaEngine resolveFaEngine(FaVoicePrefs p, {required bool piperInstalled, bool? online}) {
  if (p.emotion != 'neutral') return FaEngine.gemini; // emotion = the user asked for the only source that has it
  final isOnline = online ?? faDeviceOnline?.call() ?? true;
  return switch (p.engine) {
    FaEngine.auto => !isOnline && piperInstalled && piperPlatformSupported ? FaEngine.piper : FaEngine.edge,
    FaEngine.piper when !piperPlatformSupported => FaEngine.edge,
    final e => e,
  };
}
