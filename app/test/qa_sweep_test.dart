// QA sweep (2026-12-30): every route of one side is opened, photographed (top, one page down, end), checked by the
// detectors below, and then every tappable thing on it (first screenful + one page down) is tapped, one at a time,
// on a freshly opened copy of the route. A tap that opens a new screen, dialog or sheet photographs and checks it,
// and that new surface is crawled the same way one level deeper (its taps are checked, new surfaces photographed).
//
// Detectors (report lines in <dir>/qa_report.jsonl, one JSON object per finding):
//   exception   any FlutterError (overflow, assertion, image load, uncaught async error)
//   dead        a tap changed nothing at all (no route, text, icon, switch, dialog or snackbar change)
//   truncated   a paragraph that hit its maxLines (ellipsis) — for review
//   offscreen   a paragraph laid out past the left/right screen edge outside a horizontal scroller
//   rtl-ja      Japanese-only text laid out right-to-left with punctuation (lands on the wrong end)
//   ltr-fa      Persian-only text laid out left-to-right with punctuation/digits
//   chrome-lang a button / app bar / tab / chip / snackbar / nav label in the other side's language
//   placeholder 'null', 'Instance of', 'NaN', raw ruby markup 漢字《かな》 or {かな}, '\n' or '$' left in UI text
//   spinner     a progress indicator still turning after the screen settled
//   duplicate   two visible buttons with the same label
//   text        (not a finding) every visible paragraph with its rect, colour and size → tools/qa/analyze.py
//               checks contrast against the photographed background
//
// Skipped unless CN_QA=1. Config: CN_QA_SIDE=fa|ja, CN_QA_DARK=1|0, CN_QA_SIZE=a17|small, CN_QA_GROUP=i,
// CN_QA_GROUPS=n (routes split round-robin), CN_QA_TAPS=1|0, CN_QA_DIR=build/qa.
//   CN_QA=1 CN_QA_SIDE=fa CN_QA_DARK=1 CN_QA_SIZE=a17 flutter test test/qa_sweep_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/features/update/app_update.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'learn_fixtures.dart';

final _env = Platform.environment;
final bool _on = _env['CN_QA'] == '1';
final AppSide _side = _env['CN_QA_SIDE'] == 'ja' ? AppSide.ja : AppSide.fa;
final bool _dark = _env['CN_QA_DARK'] != '0';
final bool _small = _env['CN_QA_SIZE'] == 'small';
final int _group = int.tryParse(_env['CN_QA_GROUP'] ?? '') ?? 0;
final int _groups = int.tryParse(_env['CN_QA_GROUPS'] ?? '') ?? 1;
final bool _taps = _env['CN_QA_TAPS'] != '0';
final String _dir = _env['CN_QA_DIR'] ?? 'build/qa';
final String _only = _env['CN_QA_ONLY'] ?? ''; // comma-separated route filter (local runs)
final int _maxTaps = int.tryParse(_env['CN_QA_MAX_TAPS'] ?? '') ?? 40;
final int _maxTaps2 = int.tryParse(_env['CN_QA_MAX_TAPS2'] ?? '') ?? 24;

String get _cfg => '${_side.name}_${_dark ? 'dark' : 'light'}_${_small ? 'small' : 'a17'}';

// Galaxy A17: 1080×2400 at 2.625 → 411×914 dp. Small phone: 720×1280 at 2.0 → 360×640 dp.
Size get _logical => _small ? const Size(360, 640) : const Size(1080 / 2.625, 2400 / 2.625);
double get _dpr => _small ? 2.0 : 2.625;

const _dnaJa = '昨日、友達と駅前の喫茶店でコーヒーを飲みました。';
const _dnaFa = 'دیروز با دوستم در کافه‌ی نزدیک ایستگاه قهوه خوردیم.';

/// Every location the router knows; each side keeps the ones SideFeatures allows.
List<String> _allRoutes() {
  final ja = _side == AppSide.ja;
  final q = Uri.encodeComponent(ja ? _dnaFa : _dnaJa);
  return [
    '/splash', '/', '/translator', '/course', '/academy', '/academy/hiragana', '/academy/katakana', '/academy/kanji', '/academy/practice',
    '/dictionary', '/history', '/manga', '/favorites', '/vocabulary', '/reports', '/settings', '/notifications', '/conversation',
    '/phrasebook', '/dialogues', '/grammar', '/slang', '/kinaye', '/proverbs', '/laws', '/ja/laws', '/ai', '/ja/ai', '/my-sentence',
    '/packs', '/voice', '/theme-setup', '/appearance', '/credits', '/update', '/side-setup', '/literature', '/tour',
    '/study', '/study/split?text=$q', '/study/furigana?text=$q', '/study/deep?text=$q', '/study/tone?text=$q', '/study/dna?text=$q',
    '/study/review', '/study/cards',
    '/learn/particles', '/learn/verbs', '/learn/keigo', '/learn/culture', '/learn/cooking', '/learn/ency', '/learn/exams',
    '/ja/learn/culture', '/ja/learn/cooking', '/ja/learn/ency', '/ja/learn/exams', '/ja/learn/alphabet', '/ja/learn/writing',
    '/ja/learn/taarof', '/ja/learn/verbs', '/ja/learn/preps', '/ja/learn/grammar', '/ja/learn/phrases', '/ja/learn/dialogues',
    '/ja/learn/write-quiz', '/ja/fa-dict',
  ].where((r) => SideFeatures.allowed(r, _side)).toList();
}

String _slug(String r) {
  final p = Uri.parse(r).path;
  final s = p == '/' ? 'home' : p.substring(1).replaceAll('/', '-');
  return s.replaceAll(RegExp(r'[^a-z0-9\-]'), '');
}

// ---------------------------------------------------------------------------------------------------------------
// report

final List<String> _lines = [];
void _report(String route, String step, String kind, Object detail) {
  _lines.add(jsonEncode({'cfg': _cfg, 'route': route, 'step': step, 'kind': kind, 'detail': detail}));
}

void _flush() {
  final f = File('$_dir/qa_report.jsonl');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync('${_lines.join('\n')}\n', mode: FileMode.append);
  _lines.clear();
}

// ---------------------------------------------------------------------------------------------------------------
// helpers

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  var any = false;
  for (final f in files) {
    if (File(f).existsSync()) {
      any = true;
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
  }
  if (any) await l.load();
}

Future<void> _settle(WidgetTester t, [int n = 16]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Rect? _rectOf(Element e) {
  final ro = e.renderObject;
  if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
  try {
    final r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    return r.isFinite ? r : null;
  } catch (_) {
    return null;
  }
}

bool _inScreen(Rect r) {
  final s = _logical;
  return r.width > 2 && r.height > 2 && r.center.dx > 0 && r.center.dx < s.width && r.center.dy > 0 && r.center.dy < s.height;
}

String _textOf(Element root) {
  final b = <String>[];
  void visit(Element e) {
    final w = e.widget;
    if (w is RubyLabel) {
      b.add(w.plain);
      return;
    }
    if (w is Text) {
      b.add(w.data ?? w.textSpan?.toPlainText() ?? '');
      return;
    }
    if (w is RichText) {
      b.add(w.text.toPlainText());
      return;
    }
    if (w is Icon && w.icon != null) b.add('icon:${w.icon!.codePoint.toRadixString(16)}');
    if (w is Tooltip && w.message != null) b.add('tip:${w.message}');
    e.visitChildElements(visit);
  }

  visit(root);
  return b.where((s) => s.trim().isNotEmpty).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _hasEditable(Element root) {
  var found = false;
  void visit(Element e) {
    if (found) return;
    if (e.widget is EditableText) {
      found = true;
      return;
    }
    e.visitChildElements(visit);
  }

  visit(root);
  return found;
}

bool _hitsItself(WidgetTester t, Element e, Offset at) {
  final ro = e.renderObject;
  if (ro == null) return false;
  final result = HitTestResult();
  t.binding.hitTestInView(result, at, t.view.viewId);
  for (final entry in result.path) {
    RenderObject? n = entry.target is RenderObject ? entry.target as RenderObject : null;
    while (n != null) {
      if (n == ro) return true;
      n = n.parent;
    }
  }
  return false;
}

class _Cand {
  _Cand(this.rect, this.label, this.input, this.selected);
  final Rect rect;
  final String label;
  final bool input;

  /// Already the current one (a selected chip, segment or the current nav tab): tapping it again does nothing by design.
  final bool selected;
}

bool _isSelected(Element root) {
  bool sel(Widget w) {
    if (w is ChoiceChip) return w.selected;
    if (w is FilterChip) return w.selected;
    if (w is Radio) return true; // radio rows: picking the one already picked
    final n = w.runtimeType.toString();
    if (n == '_NavButton' || n.contains('Segment') || n.contains('Pill') || n.contains('Chip')) {
      try {
        return (w as dynamic).selected == true;
      } catch (_) {}
    }
    if (w is Semantics && w.properties.selected == true) return true;
    if (w is Tab) return false;
    return false;
  }

  var yes = sel(root.widget);
  var depth = 0;
  root.visitAncestorElements((a) {
    if (sel(a.widget)) yes = true;
    return !yes && ++depth < 6;
  });
  void down(Element e, int d) {
    if (yes || d > 6) return;
    if (sel(e.widget)) {
      yes = true;
      return;
    }
    e.visitChildElements((c) => down(c, d + 1));
  }

  down(root, 0);
  // the current tab of a TabBar
  if (!yes) {
    final tabBar = root.findAncestorWidgetOfExactType<TabBar>();
    if (tabBar != null) {
      final ctrl = tabBar.controller ?? DefaultTabController.maybeOf(root);
      final tabs = tabBar.tabs;
      final tabEl = <Element>[];
      root.visitAncestorElements((a) {
        if (tabs.contains(a.widget)) {
          tabEl.add(a);
          return false;
        }
        return true;
      });
      if (ctrl != null && tabEl.isNotEmpty && tabs.indexOf(tabEl.first.widget) == ctrl.index) yes = true;
      if (ctrl != null && tabEl.isEmpty) {
        // the tab's own InkWell sits above the Tab widget: find the Tab below it
        Widget? below;
        void look(Element e) {
          if (below != null) return;
          if (tabs.contains(e.widget)) {
            below = e.widget;
            return;
          }
          e.visitChildElements(look);
        }

        look(root);
        if (below != null && tabs.indexOf(below!) == ctrl.index) yes = true;
      }
    }
  }
  return yes;
}

/// Tappable things on screen, in reading order, one per distinct rect.
List<_Cand> _candidates(WidgetTester t) {
  final out = <_Cand>[];
  final seen = <String>{};
  final f = find.byWidgetPredicate(
    (w) => (w is InkResponse && (w.onTap != null || w.onLongPress != null)) || (w is GestureDetector && w.onTap != null),
  );
  for (final e in f.evaluate()) {
    final r = _rectOf(e);
    if (r == null || !_inScreen(r)) continue;
    final key = '${(r.left / 3).round()},${(r.top / 3).round()},${(r.width / 3).round()},${(r.height / 3).round()}';
    if (!seen.add(key)) continue;
    if (!_hitsItself(t, e, r.center)) continue; // covered (a dialog, the nav bar…)
    out.add(_Cand(r, _textOf(e), _hasEditable(e), _isSelected(e)));
  }
  out.sort((a, b) => a.rect.top != b.rect.top ? a.rect.top.compareTo(b.rect.top) : a.rect.left.compareTo(b.rect.left));
  return out;
}

/// The surface on top: screen widget types + dialogs/sheets/menus.
String _surface(WidgetTester t) {
  final types = <String>[];
  for (final e in find.byWidgetPredicate((w) {
    final n = w.runtimeType.toString();
    return n.endsWith('Screen') || n.endsWith('ScreenJa') || w is Dialog || w is AlertDialog || w is BottomSheet || n == '_PopupMenu<dynamic>' || n.startsWith('_PopupMenu');
  }).evaluate()) {
    types.add(e.widget.runtimeType.toString());
  }
  return types.join('>');
}

String _location(WidgetTester t) {
  try {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return '?';
    return GoRouter.of(ctx).routeInformationProvider.value.uri.toString();
  } catch (_) {
    return '?';
  }
}

/// Everything a tap could visibly change.
String _fingerprint(WidgetTester t) {
  final b = StringBuffer(_location(t))..write('|')..write(_surface(t))..write('|');
  for (final e in find.byWidgetPredicate((w) => true).evaluate()) {
    final w = e.widget;
    if (w is Text) {
      b.write(w.data ?? w.textSpan?.toPlainText());
    } else if (w is RichText) {
      b.write(w.text.toPlainText());
    } else if (w is Icon) {
      b.write('i${w.icon?.codePoint}${w.color?.toARGB32()}');
    } else if (w is Switch) {
      b.write('s${w.value}');
    } else if (w is Checkbox) {
      b.write('c${w.value}');
    } else if (w is EditableText) {
      b.write('e${w.controller.text}');
    } else if (w is Opacity) {
      b.write('o${w.opacity}');
    } else if (w is AnimatedOpacity) {
      b.write('o${w.opacity}');
    } else if (w is Visibility) {
      b.write('v${w.visible}');
    } else if (w is ModalBarrier) {
      b.write('MB');
    } else if (w is Container && w.decoration is BoxDecoration) {
      b.write('d${(w.decoration as BoxDecoration).color?.toARGB32()}');
    } else if (w is AnimatedContainer && w.decoration is BoxDecoration) {
      b.write('d${(w.decoration as BoxDecoration).color?.toARGB32()}');
    } else if (w is Material) {
      b.write('m${w.color?.toARGB32()}');
    } else if (w is Image) {
      b.write('img${w.image}');
    } else if (w is Slider) {
      b.write('sl${w.value}');
    } else if (w is SegmentedButton) {
      b.write('sb${w.selected}');
    } else if (w is ChoiceChip) {
      b.write('cc${w.selected}');
    } else if (w is FilterChip) {
      b.write('fc${w.selected}');
    } else if (w is CustomPaint) {
      b.write('cp${w.painter.hashCode}');
    }
    b.write(',');
  }
  return b.toString();
}

// ---------------------------------------------------------------------------------------------------------------
// detectors

final _fa = RegExp(r'[\u0600-\u06ff]');
final _ja = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');
final _punct = RegExp(r'[.?!:؟。？！、,،()（）「」«»\[\]0-9۰-۹]');
const _englishUi = {'Loading', 'Loading...', 'Error', 'Retry', 'Cancel', 'OK', 'Settings', 'Search', 'Back', 'Close', 'Next', 'Done', 'Save', 'Delete', 'Untitled', 'Exception', 'Unknown', 'Download', 'Play', 'Stop', 'Copy', 'Share'};
final _placeholder = RegExp(r"(^|[^A-Za-z])(null|undefined|NaN)([^A-Za-z]|$)|Instance of '|[\u3400-\u9fff]《|\{[\u3040-\u309f]+\}|\\n|\$\{|\$[a-z]");

bool _isChrome(Element e) {
  var chrome = false;
  var depth = 0;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is AppBar || w is ButtonStyleButton || w is NavigationBar || w is NavigationDestination || w is BottomNavigationBar || w is Tab || w is TabBar || w is SnackBar || w is Chip || w is ActionChip || w is ChoiceChip || w is FilterChip || w is Tooltip || w is NavigationRail || w is IconButton || w is PopupMenuItem) {
      chrome = true;
      return false;
    }
    if (w is Scaffold || ++depth > 30) return false;
    return true;
  });
  return chrome;
}

bool _inHorizontalScroll(Element e) {
  var yes = false;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Scrollable) {
      if (w.axisDirection == AxisDirection.left || w.axisDirection == AxisDirection.right) yes = true;
      return !yes;
    }
    if (w is OverflowBox || w is ClipRect || w is FittedBox) {
      yes = true; // deliberately clipped / scaled
      return false;
    }
    return true;
  });
  return yes;
}

Color? _colorOf(InlineSpan s) {
  if (s is TextSpan) {
    if (s.style?.color != null) return s.style!.color;
    for (final c in s.children ?? const <InlineSpan>[]) {
      final cc = _colorOf(c);
      if (cc != null) return cc;
    }
  }
  return null;
}

/// Runs every detector on what is on screen now; returns the visible text records (for contrast).
bool _visibleOnTop(WidgetTester t, RenderObject ro, Offset at) {
  final result = HitTestResult();
  t.binding.hitTestInView(result, at, t.view.viewId);
  for (final entry in result.path) {
    if (entry.target == ro) return true;
  }
  return false;
}

List<Map<String, Object?>> _detect(WidgetTester t, String route, String step) {
  final texts = <Map<String, Object?>>[];
  final ja = _side == AppSide.ja;
  final w = _logical.width;
  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    final r = _rectOf(e);
    if (r == null || !r.isFinite) continue;
    if (r.bottom < 0 || r.top > _logical.height || r.width < 1) continue;
    final txt = ro.text.toPlainText().trim();
    if (txt.isEmpty) continue;
    // icons are RichText too (one private-use glyph)
    if (txt.runes.length == 1 && txt.runes.first >= 0xe000 && txt.runes.first <= 0xf8ff) continue;
    final short = txt.length > 80 ? '${txt.substring(0, 80)}…' : txt;
    if (txt.replaceAll('\uFFFC', '').trim().isEmpty) continue; // RubyLabel rows: the words are their own paragraphs
    if (ro.didExceedMaxLines) _report(route, step, 'truncated', short);
    if ((r.right > w + 1.5 || r.left < -1.5) && !_inHorizontalScroll(e)) {
      _report(route, step, 'offscreen', '$short @ ${r.left.toStringAsFixed(0)}..${r.right.toStringAsFixed(0)}');
    }
    final hasFa = _fa.hasMatch(txt), hasJa = _ja.hasMatch(txt);
    if (hasJa && !hasFa && ro.textDirection == TextDirection.rtl && _punct.hasMatch(txt)) _report(route, step, 'rtl-ja', short);
    if (hasFa && !hasJa && ro.textDirection == TextDirection.ltr && _punct.hasMatch(txt) && !RegExp(r'[A-Za-z]').hasMatch(txt)) _report(route, step, 'ltr-fa', short);
    if (_placeholder.hasMatch(txt)) _report(route, step, 'placeholder', short);
    if (_englishUi.contains(txt)) _report(route, step, 'chrome-lang', 'English: $short');
    if (_isChrome(e)) {
      if (ja && hasFa && !hasJa) _report(route, step, 'chrome-lang', 'Persian on ja side: $short');
      if (!ja && hasJa && !hasFa) _report(route, step, 'chrome-lang', 'Japanese-only on fa side: $short');
    }
    final c = _colorOf(ro.text);
    final fs = (ro.text is TextSpan ? (ro.text as TextSpan).style?.fontSize : null) ?? 14;
    final bold = ((ro.text is TextSpan ? (ro.text as TextSpan).style?.fontWeight : null) ?? FontWeight.w400).value >= 600;
    // opacity on the way up (disabled / faded) is applied to the declared colour
    var op = 1.0;
    e.visitAncestorElements((a) {
      final aw = a.widget;
      if (aw is Opacity) op *= aw.opacity;
      if (aw is FadeTransition) op *= aw.opacity.value;
      return aw is! Scaffold;
    });
    // covered by a dialog barrier, the nav bar, an app bar… : not judged for contrast
    if (!_visibleOnTop(t, ro, Offset(r.center.dx.clamp(0, w - 1), r.center.dy.clamp(0, _logical.height - 1)))) continue;
    texts.add({
      'text': short,
      'l': r.left, 't': r.top, 'r': r.right, 'b': r.bottom,
      'argb': c?.toARGB32(), 'op': op.isFinite ? op : 1.0, 'fs': fs, 'bold': bold,
    });
  }
  for (final e in find.byWidgetPredicate((w) => w is ProgressIndicator).evaluate()) {
    final pi = e.widget as ProgressIndicator;
    final r = _rectOf(e);
    if (pi.value == null && r != null && _inScreen(r)) _report(route, step, 'spinner', pi.runtimeType.toString());
  }
  final labels = <String, int>{};
  for (final c in _candidates(t)) {
    if (c.label.isEmpty || c.label.startsWith('icon:') && !c.label.contains(' ')) continue;
    labels[c.label] = (labels[c.label] ?? 0) + 1;
  }
  labels.forEach((k, v) {
    if (v > 1) _report(route, step, 'duplicate', '$v× $k');
  });
  return texts;
}

// ---------------------------------------------------------------------------------------------------------------

final Set<String> _photographed = {};

void main() {
  setUpAll(() async {
    if (!_on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', ['${_env['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(_dir).createSync(recursive: true);
    final asset = File('assets/db/dict.sqlite.gz');
    if (asset.existsSync()) {
      final d = Directory.systemTemp.createTempSync('cn_qa');
      final f = File('${d.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
      UserStore.debugUse(UserStore.inMemory());
    }
  });
  setUp(() {
    ContentStore.clear();
    LearnPacks.clearForTests();
    LearnService.I.apiOverride = FakeLearnApi();
    LearnCache.inMemory();
    SrsStore.inMemory();
    AppUpdateGate.pending = null;
  });
  tearDown(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa, chosen: true);
    LearnPrefs.side.value = LearnerSide.fa;
    LearnService.I.apiOverride = null;
  });

  final errors = <String>[];

  Future<void> boot(WidgetTester t) async {
    t.view.physicalSize = _logical * _dpr;
    t.view.devicePixelRatio = _dpr;
    t.view.viewPadding = FakeViewPadding(top: 28 * _dpr, bottom: 20 * _dpr);
    t.view.padding = FakeViewPadding(top: 28 * _dpr, bottom: 20 * _dpr);
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv(prefs: {'theme_dark': _dark}));
    ThemeController.I.debugReset(dark: _dark);
    AppSideController.I.debugSet(_side, chosen: true);
    LearnPrefs.side.value = _side == AppSide.ja ? LearnerSide.ja : LearnerSide.fa;
    useFixtureEngine();
  }

  Future<void> open(WidgetTester t, String route) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 50));
    TranslatorController.resetShared();
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
    await _settle(t, route == '/splash' ? 6 : 16);
    // big packs (the encyclopedia) can take a moment on a busy runner
    for (var i = 0; i < 12 && find.byWidgetPredicate((w) => w is ProgressIndicator && w.value == null).evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  ScrollableState? mainScroll(WidgetTester t) {
    ScrollableState? best;
    double bestH = 0;
    for (final s in t.stateList<ScrollableState>(find.byType(Scrollable))) {
      final p = s.position;
      if (p.axis != Axis.vertical || !p.hasContentDimensions || p.maxScrollExtent <= 0) continue;
      final r = _rectOf(s.context as Element);
      if (r == null || !_inScreen(r)) continue;
      final h = r.height;
      if (h > bestH) {
        bestH = h;
        best = s;
      }
    }
    return best;
  }

  Future<void> scrollTo(WidgetTester t, int pass) async {
    if (pass == 0) return;
    final s = mainScroll(t);
    if (s == null) return;
    final p = s.position;
    final target = pass == 1 ? (p.pixels + p.viewportDimension * 0.85).clamp(0.0, p.maxScrollExtent) : p.maxScrollExtent;
    p.jumpTo(target);
    await _settle(t, 6);
    if (pass == 2) {
      // a lazy list learns its real end only once the last items are built
      for (var i = 0; i < 3; i++) {
        final q = mainScroll(t)?.position;
        if (q == null) break;
        q.jumpTo(q.maxScrollExtent);
        await _settle(t, 4);
      }
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    final root = find.byType(MaterialApp).evaluate();
    if (root.isEmpty) return;
    final img = await captureImage(root.first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$_dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    img.dispose();
  }

  void takeErrors(String route, String step) {
    for (final e in errors.toSet()) {
      _report(route, step, 'exception', e);
    }
    errors.clear();
  }

  Future<void> photo(WidgetTester t, String route, String step, String name) async {
    await shot(t, name);
    final texts = _detect(t, route, step);
    _report(route, step, 'shot', {'file': '$name.png', 'surface': _surface(t), 'location': _location(t), 'texts': texts});
  }

  /// Taps candidate [i] of pass [pass] (after reopening and replaying [path]); returns what happened.
  Future<({String fp0, String fp1, String surf0, String surf1, String label, bool input, bool selected})?> tapOne(
      WidgetTester t, String route, List<(int, int)> path, int pass, int i) async {
    await open(t, route);
    for (final (pp, pi) in path) {
      await scrollTo(t, pp);
      final cs = _candidates(t);
      if (pi >= cs.length) return null;
      await t.tapAt(cs[pi].rect.center);
      await _settle(t, 10);
    }
    await scrollTo(t, pass);
    final cs = _candidates(t);
    if (i >= cs.length) return null;
    final c = cs[i];
    final fp0 = _fingerprint(t), s0 = _surface(t);
    await t.tapAt(c.rect.center);
    await _settle(t, 10);
    return (fp0: fp0, fp1: _fingerprint(t), surf0: s0, surf1: _surface(t), label: c.label, input: c.input, selected: c.selected);
  }

  Future<void> crawl(WidgetTester t, String route, String slug, List<(int, int)> path, int depth, int cap) async {
    final found = <(String, List<(int, int)>)>[];
    var tapped = 0;
    for (final pass in [0, 1]) {
      await open(t, route);
      for (final (pp, pi) in path) {
        await scrollTo(t, pp);
        final cs = _candidates(t);
        if (pi >= cs.length) return;
        await t.tapAt(cs[pi].rect.center);
        await _settle(t, 10);
      }
      if (pass == 1 && mainScroll(t) == null) break;
      await scrollTo(t, pass);
      final n = _candidates(t).length;
      for (var i = 0; i < n && tapped < cap; i++) {
        tapped++;
        final step = '${path.map((p) => '${p.$1}.${p.$2}').join('/')}${path.isEmpty ? '' : '/'}$pass.$i';
        errors.clear();
        final r = await tapOne(t, route, path, pass, i);
        if (r == null) continue;
        final where = r.label.isEmpty ? '(no label)' : r.label;
        takeErrors(route, 'tap $step [$where]');
        if (r.input) continue;
        if (r.fp0 == r.fp1) {
          _report(route, 'tap $step', r.selected ? 'dead-selected' : 'dead', where);
        } else if (r.surf1 != r.surf0 && r.surf1.isNotEmpty) {
          final sig = r.surf1;
          if (_photographed.add(sig)) {
            final name = '${slug}__${step.replaceAll('/', '_')}';
            await photo(t, route, 'tap $step [$where] → ${r.surf1}', name);
            takeErrors(route, 'photo $name');
            found.add((sig, [...path, (pass, i)]));
          }
        }
      }
    }
    if (depth < 2) {
      for (final (_, p) in found) {
        await crawl(t, route, slug, p, depth + 1, _maxTaps2);
      }
    }
  }

  final routes = <String>[];
  if (_on) {
    final all = _allRoutes();
    for (var i = 0; i < all.length; i++) {
      if (i % _groups != _group) continue;
      if (_only.isNotEmpty && !_only.split(',').contains(all[i])) continue;
      routes.add(all[i]);
    }
  }

  for (final (idx, route) in routes.indexed) {
    final slug = '${(idx * _groups + _group).toString().padLeft(2, '0')}_${_slug(route)}';
    testWidgets('qa $_cfg $route', (t) async {
      final old = FlutterError.onError;
      FlutterError.onError = (d) {
        final txt = '$d\n${d.informationCollector?.call().join('\n') ?? ''}';
        final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(txt)?.group(0) ?? RegExp(r'creator: ([^\n]*)').firstMatch(txt)?.group(1) ?? '?';
        errors.add('${d.exceptionAsString().split('\n').first} @ $where');
      };
      try {
        await boot(t);
        await open(t, route);
        final loc = _location(t);
        if (Uri.parse(loc).path != Uri.parse(route).path && route != '/splash') {
          _report(route, 'open', 'redirect', loc);
        }
        await photo(t, route, 'open', '${slug}_0top');
        takeErrors(route, 'open');
        if (route != '/splash' && mainScroll(t) != null) {
          await scrollTo(t, 1);
          await photo(t, route, 'page2', '${slug}_1page2');
          await scrollTo(t, 2);
          await photo(t, route, 'end', '${slug}_2end');
          takeErrors(route, 'scroll');
        }
        if (route == '/tour') {
          // every page of the first-run tour (the sweep's scroll photos only reach page 1)
          for (var page = 2; page <= 12; page++) {
            final next = find.byKey(const Key('tour-next'));
            if (next.evaluate().isEmpty || find.byKey(const Key('tour')).evaluate().isEmpty) break;
            await t.tap(next);
            for (var i = 0; i < 8; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
            if (find.byKey(const Key('tour')).evaluate().isEmpty) break; // finished: back on Home
            await photo(t, route, 'page$page', '${slug}_p${page.toString().padLeft(2, '0')}');
          }
          takeErrors(route, 'tour-pages');
        }
        _photographed.add(_surface(t));
        if (_taps && route != '/splash') await crawl(t, route, slug, const [], 1, _maxTaps);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 2));
        takeErrors(route, 'teardown');
        final pending = t.takeException();
        if (pending != null) _report(route, 'end', 'exception', '$pending'.split('\n').first);
      } finally {
        FlutterError.onError = old;
        _flush();
      }
    }, timeout: const Timeout(Duration(minutes: 40)));
  }

  if (!_on) test('qa sweep (skipped: set CN_QA=1)', () {}, skip: true);
}
