// Sourced idioms and proverbs for the «کنایه و ضرب‌المثل / 慣用句《かんようく》・ことわざ» exercise, from the side's own
// packs (SlangStore): Persian side = Japanese 慣用句 / ことわざ explained in Persian (kinaye-ja, proverb-ja);
// Japanese side = Persian کنایه / ضرب‌المثل explained in Japanese (kinaye-fa, proverb-fa). Only entries with a meaning
// taken from a source (meaningSrc ≠ none) are used — never the AI explanation. Age group: under 14 sees no adult /
// insult / euphemism categories; 14–17 no adult / sexual ones (the same rule as the course).
import '../../../core/mode/app_side.dart';
import '../../slang/slang_model.dart';
import '../../slang/slang_store.dart';
import '../course_exercises.dart';

const _under14Out = {'adult', 'sexual', 'insult', 'euph', 'vulgar', 'derog'};
const _teenOut = {'adult', 'sexual'};

List<IdiomQ> idiomsFrom(Iterable<SlangEntry> entries, {required int maxAge, required bool jaSide, int cap = 400}) {
  final out = <IdiomQ>[];
  for (final e in entries) {
    if (!e.hasSourcedMeaning || e.meaningSrc == 'none' || e.meaning.trim().isEmpty) continue;
    if (maxAge < 14 && (_under14Out.contains(e.cat) || e.register.any(_under14Out.contains))) continue;
    if (maxAge < 18 && (_teenOut.contains(e.cat) || e.register.any(_teenOut.contains))) continue;
    final src = e.sources.isEmpty ? (e.meaningSrc == 'jmdict-gloss' ? 'JMdict (EDRDG)' : '') : e.sources.first.name;
    out.add(IdiomQ(
      id: e.id,
      text: e.word,
      latin: jaSide ? e.finglish : e.romaji,
      meaning: jaSide && e.meaningRuby.isNotEmpty ? e.meaningRuby : e.meaning,
      source: src,
    ));
    if (out.length >= cap) break;
  }
  return out;
}

final Map<String, Future<List<IdiomQ>>> _cache = {};

/// The side's idioms (cached per side + age); empty when the packs cannot be read.
Future<List<IdiomQ>> loadIdioms(AppSide side, {required int maxAge}) => _cache.putIfAbsent('${side.name}|$maxAge', () async {
      final jaSide = side == AppSide.ja;
      final names = jaSide ? ['kinaye-fa', 'proverb-fa'] : ['kinaye-ja', 'proverb-ja'];
      final out = <IdiomQ>[];
      for (final n in names) {
        try {
          final p = await SlangStore.instance.load(n);
          out.addAll(idiomsFrom(p.entries, maxAge: maxAge, jaSide: jaSide));
        } catch (_) {}
      }
      return out;
    });
