// «آموزش صفر تا صد» (Persian side: Japanese for Persian speakers) / 「ゼロから学ぶペルシア語」 (Japanese side: Persian
// for Japanese speakers). Two separate packs, built by tools/course/build_course.py and checked by
// tools/course/validate_course.py:
//   assets/content/course_ja.json — target Japanese, learner language Persian (Persian-speaker side only)
//   assets/content/course_fa.json — target Persian, learner language Japanese (Japanese-speaker side only)
// Updates come like the other Academy packs (GET /v1/packs/academy-course-ja | academy-course-fa, merged by id with
// «جدید / 新» badges; learn_pack.dart). This file only reads the JSON; nothing here is side-specific UI.
import '../../core/mode/app_side.dart';
import '../learn/learn_pack.dart';

/// The course pack name for a side (never the other side's pack).
String coursePackName(AppSide side) => side == AppSide.ja ? 'course_fa' : 'course_ja';

final Map<AppSide, (int, Future<CoursePack>)> _courseCache = {};

/// The side's course, parsed once per pack revision (a new Future on every build would restart FutureBuilders).
Future<CoursePack> loadCourse(AppSide side) {
  final rev = LearnPacks.revision.value;
  final c = _courseCache[side];
  if (c != null && c.$1 == rev) return c.$2;
  final f = LearnPacks.load(coursePackName(side)).then(CoursePack.new);
  _courseCache[side] = (rev, f);
  f.catchError((Object _) {
    if (identical(_courseCache[side]?.$2, f)) _courseCache.remove(side);
    return CoursePack(const {});
  });
  return f;
}

List<Map<String, dynamic>> _maps(Object? l) => [for (final m in (l as List? ?? const [])) if (m is Map) m.cast<String, dynamic>()];

/// One teachable line: a word or a sentence. [text] is the target-language text, [kana] the Japanese reading (null for
/// Persian), [latin] romaji or checked Finglish, [meaning] in the learner's language (ja side: ruby markup).
class CItem {
  CItem(this.j, {required this.lesson, required this.isWord});
  final Map<String, dynamic> j;
  final CLesson lesson;
  final bool isWord;
  String get id => j['id'] as String;
  String get text => j['t'] as String;
  String? get kana => j['k'] as String?;
  String get latin => j['r'] as String? ?? '';
  String get meaning => j['m'] as String? ?? '';
  String? get image => j['img'] as String?;

  /// Japanese: [[surface, romaji, kana, particle?], …]; Persian: the words.
  List<dynamic> get tokens => j['tok'] as List? ?? const [];

  /// Answer pieces for word-order exercises: Japanese tokens with their particles and punctuation glued to the
  /// word before; Persian words.
  List<String> chunks() {
    if (tokens.isEmpty) return text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (tokens.first is String) return [for (final t in tokens) t as String];
    final out = <String>[];
    for (final t in tokens) {
      final l = t as List;
      final s = l[0] as String;
      final particle = l.length > 3;
      final punct = RegExp(r'^[。、！？「」…〜]+$').hasMatch(s);
      final smallParticle = particle || const {'が', 'に', 'で', 'と', 'も', 'の', 'か', 'ね', 'よ', 'へ', 'を', 'から', 'まで', 'より'}.contains(s);
      if (out.isNotEmpty && (punct || smallParticle)) {
        out[out.length - 1] += s;
      } else {
        out.add(s);
      }
    }
    return out;
  }
}

class CSens {
  CSens(this.j, this.lesson);
  final Map<String, dynamic> j;
  final CLesson lesson;
  String get id => j['id'] as String;
  Map<String, dynamic> get w => (j['w'] as Map).cast<String, dynamic>();
  String get text => w['t'] as String;
  String get latin => w['r'] as String? ?? '';
  String? get kana => w['k'] as String?;
  String get translation => j['tr'] as String? ?? '';
  int get level => j['lvl'] as int? ?? 1;
  bool get slur => j['slur'] == true;
  String? s(String k) => j[k] as String?;
  Map<String, dynamic>? get ex => (j['ex'] as Map?)?.cast<String, dynamic>();
  List<String> get sources => [for (final x in (j['src'] as List? ?? const [])) '$x'];
}

class CLesson {
  CLesson(this.j, {required this.unit, required this.chapter, required this.level});
  final Map<String, dynamic> j;
  final CUnit unit;
  final CChapter chapter;
  final CLevel level;
  String get id => j['id'] as String;
  int get n => j['n'] as int? ?? 0;
  String get title => j['title'] as String;
  String get goal => j['goal'] as String? ?? '';
  int get age => j['age'] as int? ?? 0;
  bool get isNew => j['_new'] == true;
  List<String> get explain => [for (final x in (j['x'] as List? ?? const [])) '$x'];
  late final List<CItem> words = [for (final w in _maps(j['w'])) CItem(w, lesson: this, isWord: true)];
  late final List<CItem> sentences = [for (final s in _maps(j['s'])) CItem(s, lesson: this, isWord: false)];
  List<Map<String, dynamic>> get grammar => _maps(j['g']);
  List<Map<String, dynamic>> get errors => _maps(j['err']);
  List<Map<String, dynamic>> get dialogue => _maps(j['d']);
  late final List<CSens> sens = [for (final s in _maps(j['sens'])) CSens(s, this)];
  Map<String, dynamic>? get link => (j['link'] as Map?)?.cast<String, dynamic>();
  List<CItem> get items => [...words, ...sentences];
}

class CUnit {
  CUnit(this.j, this.chapter, this.level) {
    lessons = [for (final l in _maps(j['lessons'])) CLesson(l, unit: this, chapter: chapter, level: level)];
  }
  final Map<String, dynamic> j;
  final CChapter chapter;
  final CLevel level;
  late final List<CLesson> lessons;
  String get id => j['id'] as String;
  String get title => j['title'] as String;
}

class CChapter {
  CChapter(this.j, this.level) {
    units = [for (final u in _maps(j['units'])) CUnit(u, this, level)];
  }
  final Map<String, dynamic> j;
  final CLevel level;
  late final List<CUnit> units;
  String get id => j['id'] as String;
  String get title => j['title'] as String;
}

class CLevel {
  CLevel(this.j, this.index) {
    chapters = [for (final c in _maps(j['chapters'])) CChapter(c, this)];
  }
  final Map<String, dynamic> j;
  final int index;
  late final List<CChapter> chapters;
  String get id => j['id'] as String;
  String get title => j['title'] as String;
  String get desc => j['desc'] as String? ?? '';
  List<CLesson> get lessons => [for (final c in chapters) for (final u in c.units) ...u.lessons];
}

class CoursePack {
  CoursePack(this.j) {
    levels = [for (final (i, l) in _maps(j['levels']).indexed) CLevel(l, i)];
    for (final l in lessons) {
      _byId[l.id] = l;
      for (final it in l.items) {
        _items[it.id] = it;
      }
    }
  }
  final Map<String, dynamic> j;
  late final List<CLevel> levels;
  final Map<String, CLesson> _byId = {};
  final Map<String, CItem> _items = {};

  /// 'ja' (the Japanese course, Persian-speaker side) or 'fa' (the Persian course, Japanese-speaker side).
  String get target => j['target'] as String? ?? 'ja';
  bool get ja => target == 'ja';
  String get title => j['title'] as String? ?? '';
  String get intro => j['intro'] as String? ?? '';
  List<Map<String, dynamic>> get extras => _maps(j['extras']);
  List<Map<String, dynamic>> get dialects => _maps(j['dialects']);
  List<Map<String, dynamic>> get sources => _maps(j['sources']);
  Map<String, dynamic> get images => (j['images'] as Map? ?? const {}).cast<String, dynamic>();
  List<CLesson> get lessons => [for (final l in levels) ...l.lessons];
  CLesson? lesson(String id) => _byId[id];
  CItem? item(String id) => _items[id];

  /// Lessons the age group may open, in course order.
  List<CLesson> lessonsFor(int maxAge) => [for (final l in lessons) if (l.age <= maxAge) l];
}
