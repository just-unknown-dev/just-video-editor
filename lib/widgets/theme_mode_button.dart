import 'package:material_ui/material_ui.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../data/app_settings.dart';

/// Picks light, dark or the system's theme.
class ThemeModeButton extends StatelessWidget {
  const ThemeModeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = service<AppSettings>();
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: settings.themeMode,
      builder: (context, mode, _) => PopupMenuButton<ThemeMode>(
        tooltip: 'Theme',
        initialValue: mode,
        onSelected: (m) => settings.themeMode.value = m,
        icon: Icon(switch (mode) {
          ThemeMode.light => Icons.light_mode_outlined,
          ThemeMode.dark => Icons.dark_mode_outlined,
          ThemeMode.system => Icons.brightness_auto_outlined,
        }),
        itemBuilder: (_) => [
          for (final (m, label, icon) in [
            (ThemeMode.system, 'As system', Icons.brightness_auto_outlined),
            (ThemeMode.light, 'Light', Icons.light_mode_outlined),
            (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
          ])
            PopupMenuItem(
              value: m,
              child: Row(
                children: [
                  Icon(icon, size: 18),
                  const SizedBox(width: 12),
                  Expanded(child: Text(label)),
                  if (m == mode) Icon(Icons.check, size: 18, color: Palette.accentText),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
