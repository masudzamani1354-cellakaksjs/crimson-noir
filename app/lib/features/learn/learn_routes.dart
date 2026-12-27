// Routes of the new Academy sections (added to the app router with one spread, see app/router.dart).
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'conj/conjugation_screen.dart';
import 'keigo_screen.dart';
import 'particles_screen.dart';

/// Every route a LearnHubEntry may open; the hub lists only entries whose route is here.
final Map<String, Widget Function()> kLearnScreens = {
  '/learn/particles': () => const ParticlesScreen(),
  '/learn/verbs': () => const ConjugationScreen(),
  '/learn/keigo': () => const KeigoScreen(),
};

List<GoRoute> learnRoutes(GlobalKey<NavigatorState> root, Page<void> Function(GoRouterState s, Widget child) page) => [
      for (final e in kLearnScreens.entries) GoRoute(parentNavigatorKey: root, path: e.key, pageBuilder: (c, s) => page(s, e.value())),
    ];
