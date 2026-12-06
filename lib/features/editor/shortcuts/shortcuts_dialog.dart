import 'package:just_inputs/just_inputs.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/services.dart';
import '../../../app/theme.dart';
import 'editor_input.dart';

/// Lists every editor shortcut; click a key to change it (Escape cancels).
class ShortcutsDialog extends StatefulWidget {
  const ShortcutsDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog<void>(context: context, builder: (_) => const ShortcutsDialog());

  @override
  State<ShortcutsDialog> createState() => _ShortcutsDialogState();
}

class _ShortcutsDialogState extends State<ShortcutsDialog> {
  final _input = service<EditorInput>();
  late final _hook = _input.captureHook;

  void _changed() {
    _input.revision.value++;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final player = _input.player;
    final overrides = player.actions.overrides;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return AlertDialog(
      title: const Text('Keyboard shortcuts'),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 16, 0),
      content: SizedBox(
        width: 560,
        child: OutlinedButtonTheme(
          data: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Click a key, then press the new one. Escape cancels. Keys are matched by position, '
                  'so they stay put on other keyboard layouts.',
                  style: TextStyle(color: Palette.textMuted, fontSize: 13),
                ),
              ),
              for (final s in EditorInput.shortcuts)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: narrow ? 6 : 3),
                  child: _row(
                    narrow,
                    Text(s.label),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        for (final b in player.action('editor/${s.name}').def.bindings)
                          _BindingKeys(
                            binding: b,
                            player: player,
                            hook: _hook,
                            changed: overrides.keys.any((id) => _ids(b).contains(id)),
                            onChanged: _changed,
                            onReset: () async {
                              for (final id in _ids(b)) {
                                await player.resetOverrides(bindingId: id);
                              }
                              _changed();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: overrides.isEmpty
              ? null
              : () async {
                  await _input.resetAll();
                  _changed();
                },
          child: const Text('Reset all'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }

  /// Label beside the keys, or above them on narrow screens.
  static Widget _row(bool narrow, Widget label, Widget keys) => narrow
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 4), child: label),
            keys,
          ],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 170,
              child: Padding(padding: const EdgeInsets.only(top: 8), child: label),
            ),
            Expanded(child: keys),
          ],
        );

  static List<String> _ids(InputBindingDef b) => switch (b) {
    ControlBindingDef() => [b.id],
    CompositeBindingDef() => [for (final p in b.parts) p.id],
  };
}

/// One binding: a key button, or modifier buttons + key button.
class _BindingKeys extends StatelessWidget {
  const _BindingKeys({
    required this.binding,
    required this.player,
    required this.hook,
    required this.changed,
    required this.onChanged,
    required this.onReset,
  });

  final InputBindingDef binding;
  final PlayerInput player;
  final KeyboardCaptureHook hook;
  final bool changed;
  final VoidCallback onChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    Widget key(String id) => _KeyButton(player: player, bindingId: id, hook: hook, onChanged: onChanged);
    final b = binding;
    final ids = switch (b) {
      ControlBindingDef() => [b.id],
      CompositeBindingDef() => [
        ...b.parts.where((p) => p.part != 'binding').map((p) => p.id),
        ...b.parts.where((p) => p.part == 'binding').map((p) => p.id),
      ],
    };
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < ids.length; i++) ...[
          if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Text('+')),
          key(ids[i]),
        ],
        if (changed)
          IconButton(
            tooltip: 'Back to default',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.undo, size: 16),
            onPressed: onReset,
          ),
      ],
    );
  }
}

/// A key of a shortcut: tap, then press the new key (Escape, or another tap,
/// cancels). Unlike just_inputs' RebindButton it does not cover the screen
/// while listening, so touch screens without a keyboard are never stuck.
class _KeyButton extends StatefulWidget {
  const _KeyButton({required this.player, required this.bindingId, required this.hook, required this.onChanged});

  final PlayerInput player;
  final String bindingId;
  final KeyboardCaptureHook hook;
  final VoidCallback onChanged;

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  RebindingOperation? _op;

  Future<void> _toggle() async {
    final listening = _op;
    if (listening != null) {
      listening.cancel();
      return;
    }
    await rebindPlayer(
      widget.player,
      widget.bindingId,
      keyboardHook: widget.hook,
      onStart: (op) => setState(() => _op = op),
    );
    if (!mounted) return;
    setState(() => _op = null);
    widget.onChanged();
  }

  @override
  void dispose() {
    _op?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.player.manager.service;
    final label = BindingDisplay(keyboard: service.keyboard)
        .control(effectivePath(widget.player.actions, widget.bindingId));
    if (_op != null) {
      return FilledButton.tonal(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: _toggle,
        child: const Text('Press a key…', style: TextStyle(fontSize: 13)),
      );
    }
    return OutlinedButton(
      onPressed: _toggle,
      child: Text(label.isEmpty ? '—' : label, style: const TextStyle(fontSize: 13)),
    );
  }
}
