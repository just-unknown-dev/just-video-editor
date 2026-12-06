import 'package:flutter_test/flutter_test.dart';
import 'package:just_colours/just_colours.dart';
import 'package:just_video_editor/app/app.dart';
import 'package:just_video_editor/app/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // just_colours still builds on package:flutter/material.dart, a separate
  // copy of Material from the app's material_ui.
  testWidgets('the just_colours picker works inside the app shell', (tester) async {
    Color? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(AppPalette.dark),
        builder: appShell,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                picked = await ColourQuickPickerDialog.show(
                  context,
                  initialColor: const Color(0xFF3366FF),
                  title: 'Colour card',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Colour card'), findsOneWidget);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Colour card'), findsNothing);
    expect(picked?.toARGB32(), 0xFF3366FF);
  });
}
