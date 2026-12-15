import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_theme.dart';
import 'data/backup_service.dart';
import 'data/event_db.dart';
import 'data/lesson_repository.dart';
import 'data/record_db.dart';
import 'models/record_tag.dart';
import 'pages/main_page.dart';

class LingkeApp extends StatelessWidget {
  const LingkeApp({
    super.key,
    required this.repository,
    this.store,
    this.tagSource,
    this.eventSource,
    this.fileIo,
    this.clock,
  });

  final LessonRepository repository;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '观音灵课',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildLingkeTheme(Brightness.light),
      darkTheme: buildLingkeTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      builder: (BuildContext context, Widget? child) {
        final bool dark = Theme.of(context).brightness == Brightness.dark;
        final Brightness brightness =
            dark ? Brightness.dark : Brightness.light;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: lingkeSurfaceColor(brightness),
            statusBarIconBrightness:
                dark ? Brightness.light : Brightness.dark,
            statusBarBrightness:
                dark ? Brightness.dark : Brightness.light,
          ),
          child: child!,
        );
      },
      home: MainPage(
        repository: repository,
        store: store,
        tagSource: tagSource,
        eventSource: eventSource,
        fileIo: fileIo,
        clock: clock,
      ),
    );
  }
}
