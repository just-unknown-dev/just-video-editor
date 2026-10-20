import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'editor_input.dart';

/// Keyboard shortcuts for everything below it, with text fields left alone:
/// keys typed into a field are typing (Escape leaves the field), and when a
/// focused field goes away focus comes back here so shortcuts keep working.
class ShortcutScope extends StatefulWidget {
  const ShortcutScope({super.key, required this.onKey, required this.child, this.onKeyboardLost});

  /// Every key event. Return true when it ran a shortcut; [typing] says a
  /// text field has the keyboard, and the result is then ignored.
  final bool Function(KeyEvent event, {required bool typing}) onKey;

  /// The window lost the keyboard (release held keys).
  final VoidCallback? onKeyboardLost;
  final Widget child;

  @override
  State<ShortcutScope> createState() => _ShortcutScopeState();
}

class _ShortcutScopeState extends State<ShortcutScope> {
  final _node = FocusNode(debugLabel: 'Shortcuts');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final typing = textFieldHasFocus();
    final ran = widget.onKey(event, typing: typing);
    if (typing) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
        _node.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    return ran ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  void _onFocusChange(bool focused) {
    if (focused) return;
    if (FocusManager.instance.primaryFocus == null) widget.onKeyboardLost?.call();
    // A focused field that goes away (its clip was deselected) leaves focus
    // on the page, above this scope: take it back. Focus that moved
    // elsewhere (a dialog) is left alone.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _node.hasFocus) return;
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || _node.ancestors.contains(primary)) _node.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, autofocus: true, onKeyEvent: _onKey, onFocusChange: _onFocusChange, child: widget.child);
}
