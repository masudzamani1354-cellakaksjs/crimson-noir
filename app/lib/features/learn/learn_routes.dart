// Routes of the learning tools: /learn (hub), /learn/<tool>?text=…&context=…, /learn/review[?all=1], /learn/cards.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'deep_meaning.dart';
import 'furigana_tool.dart';
import 'learn_hub_screen.dart';
import 'sentence_dna.dart';
import 'split_translation.dart';
import 'srs_review_screen.dart';
import 'tone_lab.dart';

GoRoute learnRoute(GlobalKey<NavigatorState> root, Page<void> Function(GoRouterState s, Widget child) page) => GoRoute(
      parentNavigatorKey: root,
      path: '/learn',
      pageBuilder: (c, s) => page(s, const LearnHubScreen()),
      routes: [
        GoRoute(
          parentNavigatorKey: root,
          path: ':tool',
          pageBuilder: (c, s) {
            final text = s.uri.queryParameters['text'] ?? '';
            final ctx = s.uri.queryParameters['context'];
            final w = switch (s.pathParameters['tool']) {
              'split' => SplitTranslationScreen(initialText: text),
              'furigana' => FuriganaToolScreen(initialText: text),
              'deep' => DeepMeaningScreen(initialText: text, contextText: ctx),
              'tone' => ToneLabScreen(initialText: text),
              'dna' => SentenceDnaScreen(initialText: text, contextText: ctx),
              'review' => SrsReviewScreen(practiceAll: s.uri.queryParameters['all'] == '1'),
              'cards' => const SrsCardsScreen(),
              _ => const LearnHubScreen(),
            };
            return page(s, w);
          },
        ),
      ],
    );

/// Path of a tool opened on [text] (sentence actions of a translation).
String learnPath(String tool, String text, {String? context}) =>
    Uri(path: '/learn/$tool', queryParameters: {'text': text, if (context != null && context.isNotEmpty && context != text) 'context': context}).toString();
