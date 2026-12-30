import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/academy/academy_screen.dart';
import '../features/academy/stroke_practice_screen.dart';
import '../features/dictionary/dictionary_screen.dart';
import '../features/favorites/favorites_screen.dart';
import '../features/history/history_screen.dart';
import '../features/home/academy_hub_screen.dart';
import '../features/home/home_screen.dart';
import '../features/study/study_routes.dart';
import '../features/manga/manga_screen.dart';
import '../features/packs/packs_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/notifications_screen.dart';
import '../features/slang/slang_screen.dart';
import '../features/laws/laws_screen.dart';
import '../features/assistant/assistant_logic.dart' show AssistantContext;
import '../features/assistant/assistant_screen.dart';
import '../features/translation_details/translation_details_screen.dart';
import '../features/translator/translator_screen.dart';
import '../features/vocabulary/vocabulary_screen.dart';
import '../features/voice/conversation_screen.dart';
import '../features/voice/custom_practice_screen.dart';
import '../features/voice/dialogues_screen.dart';
import '../features/voice/grammar_screen.dart';
import '../features/voice/phrasebook_screen.dart';
import '../features/voice/voice_settings_screen.dart';
import '../features/settings/theme_picker.dart';
import '../core/mode/app_side.dart';
import '../features/settings/side_picker.dart';
import 'desktop_layout.dart';
import '../features/learn/learn_routes.dart';
import '../features/course/course_screens.dart';
import '../features/tour/first_run_tour.dart';
import '../features/literature/literature_screen.dart';
import 'shell.dart';
import 'splash_screen.dart';
import '../features/update/app_update.dart' show AppUpdateGate;
import '../features/update/update_screen.dart';
import 'theme.dart';
import '../features/voice/my_sentence_ja_screen.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// The tabs' navigators, kept alive like StatefulShellRoute.indexedStack, with heroes switched off in the hidden
/// tabs: Home and the translator both carry a 'feature-translator' hero, and once both tabs were open any pushed
/// page (settings, voice, packs) found two heroes with the same tag.
Widget _branchStack(BuildContext context, StatefulNavigationShell shell, List<Widget> children) =>
    _TabStack(index: shell.currentIndex, children: children);

/// IndexedStack of the tab navigators (kept alive) with a fade-through when the tab changes: only the tab coming
/// in animates (fade + settle from 96%), the hidden ones are offstage with their tickers and heroes off.
class _TabStack extends StatefulWidget {
  const _TabStack({required this.index, required this.children});
  final int index;
  final List<Widget> children;
  @override
  State<_TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<_TabStack> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: CNMotion.tab, value: 1);
  late final Animation<double> _fade = CurvedAnimation(parent: _c, curve: CNMotion.standard);
  late final Animation<double> _scale = Tween<double>(begin: 0.97, end: 1).animate(CurvedAnimation(parent: _c, curve: CNMotion.enter));

  @override
  void didUpdateWidget(covariant _TabStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      if (CN.reduceMotion(context)) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          HeroMode(
            enabled: i == widget.index,
            child: Offstage(
              offstage: i != widget.index,
              child: TickerMode(
                enabled: i == widget.index,
                child: i == widget.index
                    ? FadeTransition(
                        opacity: _fade,
                        child: ScaleTransition(scale: _scale, child: RepaintBoundary(child: widget.children[i])),
                      )
                    : RepaintBoundary(child: widget.children[i]),
              ),
            ),
          ),
      ],
    );
  }
}

/// Pushed pages: the shared-axis transition of the motion system (theme.dart).
CustomTransitionPage<void> _fadePage(GoRouterState state, Widget child) => CustomTransitionPage<void>(
  key: state.pageKey,
  child: DesktopFrame(child: child), // wide windows: centred at a readable width (no change on phones)
  transitionDuration: CNMotion.page,
  reverseTransitionDuration: CNMotion.pageReverse,
  transitionsBuilder: cnPageTransition,
);

int? _id(GoRouterState s) => int.tryParse(s.pathParameters['id'] ?? '');

GoRouter buildRouter({String initialLocation = '/splash'}) => GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: initialLocation,
  // «کشوهای جدا»: a page that belongs only to the other side is never shown (deep link, old history entry,
  // a side switch while it was open) — it falls back to Home of the current side.
  refreshListenable: AppSideController.I,
  // In-app updater: while a required update is pending (app_update.dart), every route leads to the update card.
  redirect: (context, state) {
    final p = state.uri.path;
    if (AppUpdateGate.locked && p != '/update' && p != '/splash') return '/update';
    return SideFeatures.allowed(p, AppSideController.I.value) ? null : '/';
  },
  routes: [
    GoRoute(path: '/side-setup', pageBuilder: (c, s) => NoTransitionPage(child: const SideSetupScreen())),
    GoRoute(path: '/update', pageBuilder: (c, s) => NoTransitionPage(child: const UpdateScreen())),
    GoRoute(
      path: '/splash',
      pageBuilder: (c, s) => NoTransitionPage(child: const SplashScreen()),
    ),
    StatefulShellRoute(
      builder: (context, state, shell) => AppShell(shell: shell),
      navigatorContainerBuilder: _branchStack,
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/', pageBuilder: (c, s) => _fadePage(s, const HomeScreen()))],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/translator',
              pageBuilder: (c, s) => _fadePage(s, const TranslatorScreen()),
              routes: [
                GoRoute(
                  path: 'details/:id',
                  pageBuilder: (c, s) => _fadePage(s, TranslationDetailsScreen(historyId: _id(s))),
                ),
              ],
            ),
          ],
        ),
        // «صفر تا صد» / 「ゼロから」: the zero-to-advanced course, in the middle of the bar next to the Academy.
        StatefulShellBranch(
          routes: [GoRoute(path: '/course', pageBuilder: (c, s) => _fadePage(s, const CourseTab()))],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/academy',
              pageBuilder: (c, s) => _fadePage(s, const AcademyHubScreen()),
              routes: [
                GoRoute(
                  path: 'hiragana',
                  pageBuilder: (c, s) => _fadePage(s, const AcademyScreen(script: 'hiragana')),
                ),
                GoRoute(
                  path: 'katakana',
                  pageBuilder: (c, s) => _fadePage(s, const AcademyScreen(script: 'katakana')),
                ),
                GoRoute(
                  path: 'kanji',
                  pageBuilder: (c, s) => _fadePage(s, const AcademyScreen(script: 'kanji')),
                ),
                GoRoute(
                  path: 'practice',
                  pageBuilder: (c, s) => _fadePage(s, StrokePracticeScreen(character: s.uri.queryParameters['char'])),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/dictionary', pageBuilder: (c, s) => _fadePage(s, const DictionaryScreen()))],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/history',
              pageBuilder: (c, s) => _fadePage(s, const HistoryScreen()),
              routes: [
                GoRoute(
                  path: 'item/:id',
                  pageBuilder: (c, s) => _fadePage(s, TranslationDetailsScreen(historyId: _id(s))),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/manga', pageBuilder: (c, s) => _fadePage(s, const MangaScreen())),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/favorites',
      pageBuilder: (c, s) => _fadePage(s, const FavoritesScreen()),
      routes: [
        GoRoute(
          parentNavigatorKey: rootNavigatorKey,
          path: 'item/:id',
          pageBuilder: (c, s) => _fadePage(s, TranslationDetailsScreen(historyId: _id(s))),
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/vocabulary',
      pageBuilder: (c, s) => _fadePage(s, const VocabularyScreen()),
    ),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/reports', pageBuilder: (c, s) => _fadePage(s, const ReportsScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/settings', pageBuilder: (c, s) => _fadePage(s, const SettingsScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/notifications', pageBuilder: (c, s) => _fadePage(s, const NotificationsScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/conversation', pageBuilder: (c, s) => _fadePage(s, const ConversationScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/phrasebook', pageBuilder: (c, s) => _fadePage(s, const PhrasebookScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/dialogues', pageBuilder: (c, s) => _fadePage(s, const DialoguesScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/grammar', pageBuilder: (c, s) => _fadePage(s, const GrammarScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/slang', pageBuilder: (c, s) => _fadePage(s, const SlangScreen())),
    // «قوانین ژاپن» (Persian side) / 「イランの法律」 (Japanese side): two separate screens, two packs.
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/laws', pageBuilder: (c, s) => _fadePage(s, const LawsScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/ja/laws', pageBuilder: (c, s) => _fadePage(s, const LawsScreenJa())),
    // «هوش مصنوعی» (Persian side) / 「AIアシスタント」 (Japanese side): separate screens; extra = an item to ask about.
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/ai', pageBuilder: (c, s) => _fadePage(s, AssistantScreen(initialContext: s.extra is AssistantContext ? s.extra as AssistantContext : null))),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/ja/ai', pageBuilder: (c, s) => _fadePage(s, AssistantScreenJa(initialContext: s.extra is AssistantContext ? s.extra as AssistantContext : null))),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/literature', pageBuilder: (c, s) => _fadePage(s, const LiteratureScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/kinaye', pageBuilder: (c, s) => _fadePage(s, const SlangScreen(section: 'kinaye'))),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/proverbs', pageBuilder: (c, s) => _fadePage(s, const SlangScreen(section: 'proverb'))),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/my-sentence', pageBuilder: (c, s) => _fadePage(s, const CustomPracticeScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/ja/my-sentence', pageBuilder: (c, s) => _fadePage(s, const MySentenceJaScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/packs', pageBuilder: (c, s) => _fadePage(s, const PacksScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/voice', pageBuilder: (c, s) => _fadePage(s, const VoiceSettingsScreen())),
    // first-run tour «راهنمای شروع» / 「はじめてガイド」 (also opened from Settings)
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/tour', pageBuilder: (c, s) => _fadePage(s, const FirstRunTourScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/theme-setup', pageBuilder: (c, s) => _fadePage(s, const ThemeSetupScreen())),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/appearance', pageBuilder: (c, s) => _fadePage(s, const AppearanceScreen())),
    studyRoute(rootNavigatorKey, _fadePage),
    GoRoute(parentNavigatorKey: rootNavigatorKey, path: '/credits', pageBuilder: (c, s) => _fadePage(s, const CreditsScreen())),
    ...learnRoutes(rootNavigatorKey, _fadePage), // Academy: particles, verbs, keigo, culture bridge, proverbs, exams, Persian
  ],
);
