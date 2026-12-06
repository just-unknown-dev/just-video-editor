import 'package:flutter_test/flutter_test.dart';
import 'package:just_video_editor/app/theme.dart';
import 'package:just_video_editor/widgets/adaptive_panel.dart';
import 'package:just_video_editor/widgets/editor_panel.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Brightness brightness, Widget child) => MaterialApp(
  theme: buildTheme(brightness == Brightness.dark ? AppPalette.dark : AppPalette.light),
  home: PaletteScope(
    palette: brightness == Brightness.dark ? AppPalette.dark : AppPalette.light,
    child: Scaffold(body: child),
  ),
);

Future<void> _open(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    _app(
      Brightness.dark,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showAdaptivePanel<void>(context, title: 'Speed', builder: (_) => const Text('panel body')),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('wide and landscape screens get a dialog, portrait phones a sheet', (tester) async {
    await _open(tester, const Size(1280, 800));
    expect(find.byType(PanelDialog), findsOneWidget);
    expect(find.text('Speed'), findsOneWidget);

    await _open(tester, const Size(812, 375));
    expect(find.byType(PanelDialog), findsOneWidget);

    await _open(tester, const Size(390, 844));
    expect(find.byType(PanelDialog), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('panel body'), findsOneWidget);
  });

  testWidgets('list tiles in an editor panel paint on its surface', (tester) async {
    await tester.pumpWidget(
      _app(
        Brightness.dark,
        EditorPanel(
          id: 'test',
          tabs: [PanelTab('Sounds', (_) => ListTile(selected: true, title: const Text('Click'), onTap: () {}))],
        ),
      ),
    );
    // ListTile reports a coloured box between it and its Material, which
    // would hide its highlight.
    expect(tester.takeException(), isNull);
    expect(find.text('Click'), findsOneWidget);
  });

  testWidgets('the palette follows the theme brightness', (tester) async {
    await tester.pumpWidget(_app(Brightness.light, const SizedBox()));
    expect(Palette.current, same(AppPalette.light));
    await tester.pumpWidget(_app(Brightness.dark, const SizedBox()));
    expect(Palette.current, same(AppPalette.dark));
    expect(Palette.accent, AppPalette.coral);
  });
}
