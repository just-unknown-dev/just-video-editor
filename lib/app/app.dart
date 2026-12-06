import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_settings.dart';
import '../features/library/library_page.dart';
import 'services.dart';
import 'theme.dart';

class JustVideoEditorApp extends StatefulWidget {
  const JustVideoEditorApp({super.key});

  @override
  State<JustVideoEditorApp> createState() => _JustVideoEditorAppState();
}

class _JustVideoEditorAppState extends State<JustVideoEditorApp> {
  final _settings = service<AppSettings>();
  final _light = buildTheme(AppPalette.light);
  final _dark = buildTheme(AppPalette.dark);

  @override
  void initState() {
    super.initState();
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('assets/fonts/OFL.txt'));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _settings.themeMode,
      builder: (context, mode, _) => MaterialApp(
        title: 'Just Video Editor',
        debugShowCheckedModeBanner: false,
        theme: _light,
        darkTheme: _dark,
        themeMode: mode,
        themeAnimationDuration: Duration.zero,
        builder: appShell,
        home: const LibraryPage(),
      ),
    );
  }
}

/// Wraps every route of the app, dialogs included.
Widget appShell(BuildContext context, Widget? child) => PaletteScope(
  palette: Theme.of(context).brightness == Brightness.dark ? AppPalette.dark : AppPalette.light,
  // just_colours' picker dialogs still build on package:flutter/material.dart,
  // a separate copy of Material that cannot see this app's theme or
  // localizations. The bridge gives it the colour scheme, text theme and
  // Material localizations (not the component themes). Remove it once
  // just_colours moves to material_ui.
  // ignore: deprecated_member_use
  child: MaterialUiCompatibilityBridge(child: child!),
);
