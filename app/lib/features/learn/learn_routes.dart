// Routes of the new Academy sections (added to the app router with one spread, see app/router.dart).
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../cooking/cooking_screen.dart';
import '../fa_dict/fa_dict_screen.dart';
import 'conj/conjugation_screen.dart';
import 'culture_screen.dart';
import 'exams/exam_screen.dart';
import 'fa/fa_course_screen.dart';
import 'fa/fa_grammar_screen.dart';
import 'fa/fa_phrases_screen.dart';
import 'fa/fa_write_quiz.dart';
import 'keigo_screen.dart';
import 'particles_screen.dart';

/// Every route a LearnHubEntry may open; the hub lists only entries whose route is here.
final Map<String, Widget Function()> kLearnScreens = {
  '/learn/particles': () => const ParticlesScreen(),
  '/learn/verbs': () => const ConjugationScreen(),
  '/learn/keigo': () => const KeigoScreen(),
  '/learn/culture': () => const CultureScreen(),
  '/learn/cooking': () => const CookingScreen(),
  '/learn/ency': () => const EncyclopediaScreen(),
  '/learn/exams': () => const ExamsScreen(),
  // Japanese-speaker side (Japanese UI, learns Persian): its own routes, never mixed with the ones above.
  '/ja/learn/culture': () => const CultureScreenJa(),
  '/ja/learn/cooking': () => const CookingScreenJa(),
  '/ja/learn/ency': () => const EncyclopediaScreenJa(),
  '/ja/learn/exams': () => const FaTestsScreen(),
  '/ja/learn/alphabet': () => const FaAlphabetScreen(),
  '/ja/learn/writing': () => const FaWritingScreen(),
  '/ja/learn/taarof': () => const FaTaarofScreen(),
  '/ja/learn/verbs': () => const FaConjScreen(),
  '/ja/learn/preps': () => const FaPrepsScreen(),
  '/ja/learn/grammar': () => const FaGrammarScreen(),
  '/ja/learn/phrases': () => const FaPhrasebookScreen(),
  '/ja/learn/dialogues': () => const FaDialoguesScreen(),
  '/ja/learn/write-quiz': () => const FaWriteQuizScreen(),
  // the Persian-headword dictionary (Japanese side; registered as SideFeature 'fa-dict', Home + Academy)
  '/ja/fa-dict': () => const FaDictScreen(),
};

List<GoRoute> learnRoutes(GlobalKey<NavigatorState> root, Page<void> Function(GoRouterState s, Widget child) page) => [
      for (final e in kLearnScreens.entries) GoRoute(parentNavigatorKey: root, path: e.key, pageBuilder: (c, s) => page(s, e.value())),
    ];
