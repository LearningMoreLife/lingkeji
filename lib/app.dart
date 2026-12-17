import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_theme.dart';
import 'data/backup_service.dart';
import 'data/data_revision.dart';
import 'data/edition_settings.dart';
import 'data/event_db.dart';
import 'data/pack_catalog.dart';
import 'data/pack_settings.dart';
import 'data/record_db.dart';
import 'models/record_tag.dart';
import 'pages/main_page.dart';

class LingkeApp extends StatefulWidget {
  const LingkeApp({
    super.key,
    required this.catalog,
    this.store,
    this.tagSource,
    this.eventSource,
    this.fileIo,
    this.clock,
    this.packSettings,
    this.editionSettings,
  });

  final PackCatalog catalog;
  final RecordStore? store;
  final TagSource? tagSource;
  final EventSource? eventSource;
  final BackupFileIo? fileIo;
  final DateTime Function()? clock;
  final PackSettingsSource? packSettings;
  final EditionSettingsSource? editionSettings;

  @override
  State<LingkeApp> createState() => _LingkeAppState();
}

class _LingkeAppState extends State<LingkeApp> {
  late PackCatalog _catalog = widget.catalog;

  EditionSettingsSource get _editionSettings =>
      widget.editionSettings ?? const AppEditionSettings();

  @override
  void initState() {
    super.initState();
    kDataRevision.addListener(_onDataRevisionChanged);
    _syncEditionFromSettings();
  }

  @override
  void didUpdateWidget(covariant LingkeApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.catalog != oldWidget.catalog) {
      _catalog = widget.catalog;
    }
  }

  @override
  void dispose() {
    kDataRevision.removeListener(_onDataRevisionChanged);
    super.dispose();
  }

  void _onDataRevisionChanged() {
    // 覆盖恢复会连同 app_setting 一起替换，底本选择也要跟着重读。
    _syncEditionFromSettings();
  }

  Future<void> _syncEditionFromSettings() async {
    final String editionId;
    try {
      editionId = await _editionSettings.loadGuanyinEditionId();
    } catch (e) {
      debugPrint('读取观音灵课底本失败：$e');
      return;
    }
    if (!mounted) return;
    final String resolved = normalizeGuanyinEditionId(editionId);
    if (resolved == _catalog.guanyinEditionId) return;
    final PackCatalog next = _catalog.withGuanyinEdition(resolved);
    if (identical(next, _catalog)) return;
    setState(() => _catalog = next);
  }

  Future<bool> _selectGuanyinEdition(String editionId) async {
    final String resolved = normalizeGuanyinEditionId(editionId);
    try {
      await _editionSettings.saveGuanyinEditionId(resolved);
    } catch (e) {
      debugPrint('保存观音灵课底本失败：$e');
      return false;
    }
    if (!mounted) return true;
    final PackCatalog next = _catalog.withGuanyinEdition(resolved);
    if (identical(next, _catalog) && resolved != _catalog.guanyinEditionId) {
      return false;
    }
    if (!identical(next, _catalog)) {
      setState(() => _catalog = next);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '灵课记',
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
        catalog: _catalog,
        store: widget.store,
        tagSource: widget.tagSource,
        eventSource: widget.eventSource,
        fileIo: widget.fileIo,
        clock: widget.clock,
        packSettings: widget.packSettings,
        onSelectGuanyinEdition: _selectGuanyinEdition,
      ),
    );
  }
}