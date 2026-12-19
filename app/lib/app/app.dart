import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'router.dart';
import 'theme.dart';

class CrimsonNoirApp extends StatefulWidget {
  const CrimsonNoirApp({super.key, this.router});
  final GoRouter? router;
  @override
  State<CrimsonNoirApp> createState() => _CrimsonNoirAppState();
}

class _CrimsonNoirAppState extends State<CrimsonNoirApp> {
  late final GoRouter _router = widget.router ?? buildRouter();

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Crimson Noir',
      debugShowCheckedModeBanner: false,
      theme: CNTheme.dark(),
      darkTheme: CNTheme.dark(),
      themeMode: ThemeMode.dark,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: _router,
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox()),
    );
  }
}
