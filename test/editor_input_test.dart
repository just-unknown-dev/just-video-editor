import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_di/just_di.dart';
import 'package:just_inputs/just_inputs.dart';
import 'package:just_video_editor/features/editor/shortcuts/editor_input.dart';
import 'package:just_video_editor/features/editor/shortcuts/shortcuts_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EditorInput input;
  late List<String> fired;

  Future<void> pumpEditor(WidgetTester tester) async {
    fired = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            fired.addAll(input.handle(event));
            return KeyEventResult.handled;
          },
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> chord(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final k in keys) {
      await tester.sendKeyDownEvent(k);
    }
    for (final k in keys.reversed) {
      await tester.sendKeyUpEvent(k);
    }
  }

  setUp(() async {
    input = await EditorInput.withStore(MemoryInputOverrideStore());
  });

  testWidgets('single keys and modifier chords run their shortcuts', (tester) async {
    await pumpEditor(tester);
    await chord(tester, [LogicalKeyboardKey.space]);
    await chord(tester, [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.keyZ]);
    await chord(tester, [LogicalKeyboardKey.keyS]);
    expect(fired, ['playPause', 'undo', 'split']);
  });

  testWidgets('a chord runs only the shortcut with exactly its modifiers', (tester) async {
    await pumpEditor(tester);
    await chord(tester, [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.keyZ]);
    await chord(tester, [LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.delete]);
    await chord(tester, [LogicalKeyboardKey.delete]);
    expect(fired, ['redo', 'rippleDelete', 'delete']);
  });

  testWidgets('held arrows repeat frame steps', (tester) async {
    await pumpEditor(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(fired, ['frameForward', 'frameForward', 'frameForward']);
  });

  testWidgets('rebound keys take over and are labelled', (tester) async {
    await pumpEditor(tester);
    final split = input.player.action('editor/split').def.bindings.first;
    input.player.overrides = input.player.overrides.withPath(split.id, '<Keyboard>/x');
    expect(input.labelOf('split'), 'X');
    expect(input.labelOf('undo'), 'Ctrl + Z');
    await chord(tester, [LogicalKeyboardKey.keyX]);
    await chord(tester, [LogicalKeyboardKey.keyS]);
    expect(fired, ['split']);
  });

  testWidgets('the shortcuts editor rebinds a key and can cancel', (tester) async {
    JustDi.registerSingleton<EditorInput>(input);
    addTearDown(JustDi.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ShortcutsDialog())));
    await tester.pump();

    await tester.tap(find.widgetWithText(OutlinedButton, 'K'));
    await tester.pump();
    expect(find.text('Press a key…'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.pump();
    await tester.pump();
    expect(find.text('Press a key…'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'J'), findsOneWidget);
    expect(input.labelOf('pause'), 'J');

    // A second tap cancels a rebind without changing anything.
    await tester.tap(find.widgetWithText(OutlinedButton, 'L'));
    await tester.pump();
    await tester.tap(find.text('Press a key…'));
    await tester.pump();
    await tester.pump();
    expect(find.widgetWithText(OutlinedButton, 'L'), findsOneWidget);
  });
}
