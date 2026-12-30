// «کشوهای جدا» — the app has two fully separate sides:
//   AppSide.fa — a Persian speaker learning Japanese: UI in Persian (RTL), every feature shows Japanese to learn.
//   AppSide.ja — a Japanese speaker learning Persian: UI in plain Japanese (LTR, furigana on hard kanji), every
//                feature shows Persian to learn.
// No screen mixes the two and no screen has its own direction switch. The ONLY ways to change side are the
// first-run picker and Settings («زبان من / わたしの言葉»). Translator and conversation stay two-way, but their UI
// and explanations follow the side.
//
// API for features (other branches rebase onto this):
//   AppSideController.I            — ValueNotifier<AppSide>; .value, .chosen, await .set(side)
//   AppSide.of(context)            — current side, rebuilds the widget when it changes (needs AppSideScope above,
//                                    which CrimsonNoirApp installs; falls back to AppSideController.I.value)
//   tr(fa, ja)                     — the label for the current side (plain strings; use rb() for furigana)
//   rb('辞書', 'じしょ')              — '辞書《じしょ》' ruby markup: Text widgets show it as 辞書（じしょ）via
//                                    plainRuby(); RubyLabel (core/widgets/ruby_label.dart) draws real furigana
//   SideFeatures.register(SideFeature(...)) — a feature declares which side(s) it belongs to, its route, where it
//                                    shows (home / academy / nav) and its titles per side. Home, Academy and the
//                                    router read SideFeatures.forSide(side, place). A route registered only for the
//                                    other side redirects to '/' (SideFeatures.allowed).
//   Register in lib/core/mode/side_features.dart (one list, both sides) or call SideFeatures.register() from the
//   feature's own init before runApp.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ja_catalog.dart';
import 'side_features.dart' show registerBuiltInSideFeatures;

enum AppSide {
  /// Persian speaker learning Japanese (default, the original app).
  fa,

  /// Japanese speaker learning Persian (reverse mode).
  ja;

  /// The user's own language: UI and explanations.
  String get ui => name;

  /// The language this side learns.
  String get target => this == AppSide.fa ? 'ja' : 'fa';

  Locale get locale => Locale(ui);
  TextDirection get textDirection => this == AppSide.fa ? TextDirection.rtl : TextDirection.ltr;

  /// How the side is named in the pickers (each in its own language).
  String get pickerTitle => this == AppSide.fa ? 'فارسی‌زبانم — ژاپنی یاد می‌گیرم' : '日本語《にほんご》が母語《ぼご》 — ペルシア語《ご》を学《まな》ぶ';
  String get pickerShort => this == AppSide.fa ? 'فارسی' : '日本語';

  /// Current side, rebuilding [context] when it changes.
  static AppSide of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSideScope>()?.notifier?.value ?? AppSideController.I.value;

  static AppSide parse(String? s) => s == 'ja' ? AppSide.ja : AppSide.fa;
}

class AppSideController extends ValueNotifier<AppSide> {
  AppSideController._() : super(AppSide.fa);
  static final AppSideController I = AppSideController._();

  static const kSide = 'app.side';
  static const kChosen = 'app.side_chosen';

  bool _chosen = false;

  /// True once the user picked a side (first-run picker or Settings).
  bool get chosen => _chosen;

  /// Reads the saved side. Older builds kept the learning-tools side in `learn.side`; it is taken over once.
  Future<void> load([SharedPreferences? prefs]) async {
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      final s = p.getString(kSide) ?? p.getString('learn.side');
      value = AppSide.parse(s);
      _chosen = p.getBool(kChosen) ?? false;
    } catch (_) {}
  }

  Future<void> set(AppSide side, {bool chosen = true}) async {
    value = side;
    _chosen = _chosen || chosen;
    notifyListeners(); // also when the side is unchanged but the first-run pick was just made
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(kSide, side.name);
      await p.setString('learn.side', side.name); // learning tools' older key, kept in step
      if (chosen) await p.setBool(kChosen, true);
    } catch (_) {}
  }

  @visibleForTesting
  void debugSet(AppSide side, {bool chosen = true}) {
    value = side;
    _chosen = chosen;
    notifyListeners();
  }
}

/// Puts the side in the widget tree (installed once by CrimsonNoirApp).
class AppSideScope extends InheritedNotifier<AppSideController> {
  AppSideScope({super.key, required super.child}) : super(notifier: AppSideController.I);
}

/// Label for the current side. Read at build time; widgets under [AppSideScope] that call [AppSide.of] rebuild on
/// a change, and the app rebuilds every page when the side changes anyway.
/// The direction a piece of text reads in, from its first strong letter: Persian/Arabic script → RTL, anything else
/// (kana, kanji, Latin) → LTR. For text whose language is not known in advance (an AI answer, a meaning that is
/// Persian on one side and Japanese on the other), so Japanese is never laid out inside an RTL box.
TextDirection textDirOf(String s) {
  for (final r in s.runes) {
    if ((r >= 0x0590 && r <= 0x08ff) || (r >= 0xfb1d && r <= 0xfeff)) return TextDirection.rtl;
    if ((r >= 0x41 && r <= 0x5a) || (r >= 0x61 && r <= 0x7a) || (r >= 0x3040 && r <= 0x9fff) || (r >= 0xc0 && r <= 0x24f)) return TextDirection.ltr;
  }
  return AppSideController.I.value.textDirection;
}

/// The "go on / open" chevron: › on the Japanese (LTR) side, ‹ on the Persian (RTL) side. Material's chevrons follow
/// the text direction (matchTextDirection), so the same "right" chevron draws ‹ inside right-to-left text; the old
/// chevron_left on the Persian side was mirrored into › (pointing backwards) — found on the tour shots 2026-12-31.
IconData get forwardChevron => Icons.chevron_right_rounded;

/// The "back / previous" chevron (mirrored the same way).
IconData get backChevron => Icons.chevron_left_rounded;

String tr(String fa, String ja) => AppSideController.I.value == AppSide.ja ? ja : fa;

bool get isJaSide => AppSideController.I.value == AppSide.ja;

/// Ruby markup for one word: base《reading》. Only readings written by hand by an editor, never generated.
String rb(String base, String reading) => '$base《$reading》';

final _ruby = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');

/// Ruby markup as plain text: 辞書《じしょ》 → 辞書（じしょ）. For places that draw plain [Text].
String plainRuby(String s) => s.replaceAllMapped(_ruby, (m) => '${m[1]}（${m[2]}）');

/// Ruby markup with the readings dropped: 辞書《じしょ》 → 辞書 (semantics labels, search keys).
String rubyBase(String s) => s.replaceAllMapped(_ruby, (m) => m[1]!);

/// [tr] for strings that may carry ruby markup, rendered as plain text.
/// Ruby markup reduced to the readings: 単語《たんご》 → たんご. For places too small for furigana (chips, tooltips).
String kanaOnly(String s) => s.replaceAllMapped(_ruby, (m) => m[2]!);

String trp(String fa, String ja) => plainRuby(tr(fa, ja));

/// A Persian label kept in a const table (part-of-speech names, effect names, error texts…), shown in plain
/// Japanese on the Japanese-speaker side (kJaCatalog, ruby rendered as 漢字（かな）). Unknown labels pass through.
String loc(String fa) => isJaSide ? plainRuby(kJaCatalog[fa] ?? fa) : fa;

/// [loc] keeping ruby markup (for RubyLabel).
String locRuby(String fa) => isJaSide ? (kJaCatalog[fa] ?? fa) : fa;

/// Sizes and clock times in the Japanese-side strings (Latin digits).
String jaMb(num bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';
String jaClock(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Where a feature shows up.
enum SidePlace { home, academy, nav }

class SideFeature {
  const SideFeature({
    required this.id,
    required this.sides,
    required this.route,
    required this.titleFa,
    required this.titleJa,
    this.subtitleFa = '',
    this.subtitleJa = '',
    this.places = const {SidePlace.home},
    this.icon,
    this.glyphFa,
    this.glyphJa,
    this.push = true,
    this.isNew = false,
  });

  final String id;
  final Set<AppSide> sides;

  /// go_router location ('/slang'). Sub-routes ('/slang/...') follow the same rule.
  final String route;
  final String titleFa, titleJa, subtitleFa, subtitleJa;
  final Set<SidePlace> places;
  final IconData? icon;
  final String? glyphFa, glyphJa;

  /// push (on top of the shell) instead of go (a shell tab).
  final bool push;

  /// Shows a «جدید» / 「新」 badge on its Home tile and Academy card.
  final bool isNew;

  String title(AppSide s) => s == AppSide.ja ? titleJa : titleFa;
  String subtitle(AppSide s) => s == AppSide.ja ? subtitleJa : subtitleFa;
  String? glyph(AppSide s) => s == AppSide.ja ? (glyphJa ?? glyphFa) : glyphFa;
  bool on(AppSide s) => sides.contains(s);
}

class SideFeatures {
  SideFeatures._();
  static final List<SideFeature> _store = [];

  /// The built-in list is registered on first use (main() also does it before the first frame).
  static List<SideFeature> get _all {
    registerBuiltInSideFeatures();
    return _store;
  }

  /// Adds (or replaces, by id) a feature.
  static void register(SideFeature f) {
    _store.removeWhere((x) => x.id == f.id);
    _store.add(f);
  }

  static void registerAll(Iterable<SideFeature> fs) => fs.forEach(register);

  static List<SideFeature> get all => List.unmodifiable(_all);

  static List<SideFeature> forSide(AppSide side, [SidePlace? place]) =>
      [for (final f in _all) if (f.on(side) && (place == null || f.places.contains(place))) f];

  static SideFeature? byId(String id) => _all.where((f) => f.id == id).firstOrNull;

  /// False when [location] belongs only to features of the other side. Locations no feature claims are allowed
  /// (shared screens: settings, history, translator…).
  static bool allowed(String location, AppSide side) {
    final path = Uri.tryParse(location)?.path ?? location;
    SideFeature? best;
    for (final f in _all) {
      if (path == f.route || path.startsWith('${f.route}/')) {
        if (best == null || f.route.length > best.route.length) best = f;
      }
    }
    if (best == null) {
      // unclaimed: shared, except the side-only route trees (/ja/... is the Japanese side's, /learn/... the Persian
      // side's), so a route added later without a registry entry still never leaks to the other side
      if (path.startsWith('/ja/')) return side == AppSide.ja;
      if (path.startsWith('/learn/')) return side == AppSide.fa;
      return true;
    }
    // another feature with the same route on this side (e.g. one screen serving both sides) also allows it
    return _all.any((f) => f.route == best!.route && f.on(side));
  }
}
