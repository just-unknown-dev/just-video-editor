import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_video_editor/features/editor/shortcuts/editor_input.dart';
import 'package:just_video_editor/features/editor/shortcuts/shortcut_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int shortcuts;
  late ValueNotifier<bool> showField;

  setUp(() {
    shortcuts = 0;
    showField = ValueNotifier(true);
  });

  Future<void> pumpEditor(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ShortcutScope(
          onKey: (event, {required typing}) {
            if (typing || event is! KeyDownEvent) return false;
            shortcuts++;
            return true;
          },
          child: Builder(
            builder: (context) => Column(
              children: [
                // Like the inspector: the field exists while its clip is selected.
                ValueListenableBuilder<bool>(
                  valueListenable: showField,
                  builder: (context, show, _) => show ? const TextField() : const SizedBox.shrink(),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(content: TextField(autofocus: true)),
                  ),
                  child: const Text('dialog'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('keys typed into a text field are not shortcuts', (tester) async {
    await pumpEditor(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    expect(shortcuts, 1, reason: 'nothing typed into: the key is a shortcut');

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(textFieldHasFocus(), isTrue);
    for (final key in [LogicalKeyboardKey.keyS, LogicalKeyboardKey.space, LogicalKeyboardKey.comma]) {
      await tester.sendKeyEvent(key);
    }
    expect(shortcuts, 1, reason: 'typing in the field');
  });

  testWidgets('Escape leaves the field and shortcuts work again', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(textFieldHasFocus(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    expect(shortcuts, 1);
  });

  testWidgets('when the focused field goes away, shortcuts keep working', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    showField.value = false; // the clip was deselected
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    expect(shortcuts, 1);
  });

  testWidgets('a dialog keeps the keyboard', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.text('dialog'));
    await tester.pumpAndSettle();
    expect(textFieldHasFocus(), isTrue, reason: 'the dialog field has focus');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    expect(shortcuts, 0);
  });
}
