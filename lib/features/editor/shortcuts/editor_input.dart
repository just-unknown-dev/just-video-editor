import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:just_inputs/just_inputs.dart';
import 'package:just_storage/just_storage.dart';

/// Whether a text field has the keyboard, so keys are typing rather than
/// shortcuts. The focus node of a field belongs to a widget inside its
/// [EditableText], so the field is found among the focused widget's
/// ancestors.
bool textFieldHasFocus() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null || !context.mounted) return false;
  return context.widget is EditableText || context.findAncestorStateOfType<EditableTextState>() != null;
}

/// One editor command a key can run.
class EditorShortcut {
  const EditorShortcut(this.name, this.label, this.keys, {this.repeats = false});

  /// Action name in the `editor` map.
  final String name;
  final String label;

  /// Default keys, like `mod+shift+z` (`mod` is Ctrl, or Cmd on macOS).
  final List<String> keys;

  /// Runs again while the key is held (frame stepping, zoom).
  final bool repeats;
}

/// The editor's keyboard shortcuts, as just_inputs actions: keys are bound
/// by position, every binding can be changed in the shortcuts editor, and
/// changes are kept on this device.
class EditorInput {
  EditorInput._(this.service, this.player);

  static Future<EditorInput> open() async => withStore(_StoredOverrides(await JustStorage.standard()));

  /// With rebound keys kept in [store] (tests pass a memory store).
  static Future<EditorInput> withStore(InputOverrideStore store) async {
    final service = InputService()..loadAsset(InputActionAsset.parse(jsonEncode(assetJson())));
    service.overrideStore = store;
    await service.players.preloadOverrides();
    final player = service.players.join([service.keyboard], ignoreHeld: false);
    return EditorInput._(service, player);
  }

  final InputService service;
  final PlayerInput player;

  /// Bumped when bindings change, so labels refresh.
  final ValueNotifier<int> revision = ValueNotifier(0);

  final Stopwatch _clock = Stopwatch()..start();

  static const shortcuts = [
    EditorShortcut('playPause', 'Play / pause', ['space']),
    EditorShortcut('pause', 'Pause', ['k']),
    EditorShortcut('play', 'Play', ['l']),
    EditorShortcut('split', 'Split at playhead', ['s', 'mod+b']),
    EditorShortcut('delete', 'Delete', ['delete', 'backspace']),
    EditorShortcut('rippleDelete', 'Ripple delete', ['shift+delete']),
    EditorShortcut('undo', 'Undo', ['mod+z']),
    EditorShortcut('redo', 'Redo', ['mod+shift+z', 'mod+y']),
    EditorShortcut('duplicate', 'Duplicate', ['mod+d']),
    EditorShortcut('copy', 'Copy', ['mod+c']),
    EditorShortcut('paste', 'Paste', ['mod+v']),
    EditorShortcut('selectAll', 'Select all', ['mod+a']),
    EditorShortcut('deselect', 'Deselect', ['escape']),
    EditorShortcut('frameBack', 'Previous frame', ['leftArrow'], repeats: true),
    EditorShortcut('frameForward', 'Next frame', ['rightArrow'], repeats: true),
    EditorShortcut('secondBack', 'Back 1 second', ['shift+leftArrow'], repeats: true),
    EditorShortcut('secondForward', 'Forward 1 second', ['shift+rightArrow'], repeats: true),
    EditorShortcut('goToStart', 'Go to start', ['home']),
    EditorShortcut('goToEnd', 'Go to end', ['end']),
    EditorShortcut('marker', 'Add marker', ['m']),
    EditorShortcut('addText', 'Add text', ['t']),
    EditorShortcut('zoomIn', 'Zoom timeline in', ['mod+equals'], repeats: true),
    EditorShortcut('zoomOut', 'Zoom timeline out', ['mod+minus'], repeats: true),
    EditorShortcut('markIn', 'Source: mark in', ['i']),
    EditorShortcut('markOut', 'Source: mark out', ['o']),
    EditorShortcut('insertSource', 'Source: insert at playhead', ['comma']),
    EditorShortcut('overwriteSource', 'Source: overwrite at playhead', ['period']),
    EditorShortcut('workspace1', 'Edit workspace', ['alt+1']),
    EditorShortcut('workspace2', 'Colour workspace', ['alt+2']),
    EditorShortcut('workspace3', 'Audio workspace', ['alt+3']),
    EditorShortcut('workspace4', 'Effects workspace', ['alt+4']),
    EditorShortcut('workspace5', 'Captions workspace', ['alt+5']),
  ];

  /// The input asset: one `editor` map, keyboard only.
  static Map<String, Object?> assetJson({TargetPlatform? platform}) {
    final mod = (platform ?? defaultTargetPlatform) == TargetPlatform.macOS ? 'meta' : 'ctrl';
    var next = 1;
    String id(String prefix) => '$prefix${next++}';
    String path(String key) => '<Keyboard>/${key == 'mod' ? mod : key}';
    Map<String, Object?> binding(String keys) {
      final parts = keys.split('+');
      final key = parts.removeLast();
      if (parts.isEmpty) return {'id': id('b'), 'path': path(key)};
      return {
        'id': id('b'),
        'composite': parts.length == 1 ? 'OneModifier' : 'TwoModifiers',
        'parts': [
          if (parts.length == 1)
            {'id': id('b'), 'part': 'modifier', 'path': path(parts[0])}
          else ...[
            {'id': id('b'), 'part': 'modifier1', 'path': path(parts[0])},
            {'id': id('b'), 'part': 'modifier2', 'path': path(parts[1])},
          ],
          {'id': id('b'), 'part': 'binding', 'path': path(key)},
        ],
      };
    }

    final maps = [
      {
        'id': id('m'),
        'name': 'editor',
        'actions': [
          for (final s in shortcuts)
            {
              'id': id('a'),
              'name': s.name,
              'displayName': s.label,
              'type': 'button',
              'bindings': [for (final k in s.keys) binding(k)],
            },
        ],
      },
    ];
    return {
      'format': 'just_inputs',
      'version': 3,
      'nextId': next,
      'schemes': [
        {
          'name': 'Keyboard',
          'devices': [
            {'layout': InputLayouts.keyboard},
          ],
        },
      ],
      'maps': maps,
    };
  }

  /// Feeds [event] and returns the shortcuts it runs. A shortcut runs only
  /// with exactly its modifiers held, so Shift+Delete is not also Delete.
  List<String> handle(KeyEvent event) {
    service.handleKeyEvent(event);
    pump();
    final held = _heldModifiers();
    return [
      for (final s in shortcuts)
        if (_fired(s, event) && _modifierSets(s.name).any((set) => setEquals(set, held))) s.name,
    ];
  }

  bool _fired(EditorShortcut s, KeyEvent event) {
    final action = player.action('editor/${s.name}');
    if (action.wasPerformedThisFrame()) return true;
    return s.repeats && event is KeyRepeatEvent && action.isPressed() && _boundTo(s.name, event.physicalKey);
  }

  /// Replays queued input now (key handling and rebinding both need it).
  void pump() => service.update(_clock.elapsedMicroseconds / 1e6);

  /// The window lost the keyboard.
  void releaseAll() {
    service.releaseKeyboard();
    pump();
  }

  /// How [shortcut] is typed now, like `Ctrl + Z`.
  String labelOf(String shortcut) =>
      BindingDisplay(keyboard: service.keyboard).action(player.actions, 'editor/$shortcut');

  /// Every binding of [shortcut], as typed now.
  List<String> bindingLabels(String shortcut) {
    final display = BindingDisplay(keyboard: service.keyboard);
    final def = player.action('editor/$shortcut').def;
    return [for (final b in def.bindings) display.binding(b, player.actions.overrides)];
  }

  Future<void> resetAll() async {
    await player.resetOverrides();
    revision.value++;
  }

  /// A capture hook for rebinding that replays input after every key, so
  /// the rebind hears it at once.
  KeyboardCaptureHook get captureHook => _PumpingHook(this);

  // ---------------------------------------------------------------------------

  /// Modifier sets that run [shortcut], one per binding (its overrides
  /// applied). Only Ctrl/Shift/Alt/Meta count.
  List<Set<String>> _modifierSets(String shortcut) {
    final overrides = player.actions.overrides;
    final def = player.action('editor/$shortcut').def;
    return [
      for (final b in def.bindings)
        switch (b) {
          ControlBindingDef() => <String>{},
          CompositeBindingDef() => {
            for (final p in b.parts)
              if (p.part != 'binding') ?_modifierOf(overrides[p.id] ?? p.path),
          },
        },
    ];
  }

  bool _boundTo(String shortcut, PhysicalKeyboardKey key) {
    final overrides = player.actions.overrides;
    final def = player.action('editor/$shortcut').def;
    for (final b in def.bindings) {
      final path = switch (b) {
        ControlBindingDef() => overrides[b.id] ?? b.path,
        CompositeBindingDef() => [
          for (final p in b.parts)
            if (p.part == 'binding') overrides[p.id] ?? p.path,
        ].firstOrNull,
      };
      final info = path == null ? null : KeyboardKeys.byName(ControlPath.tryParse(path)?.control ?? '');
      if (info != null && info.keys.contains(key)) return true;
    }
    return false;
  }

  static String? _modifierOf(String path) {
    final control = ControlPath.tryParse(path)?.control.toLowerCase() ?? '';
    for (final m in const ['ctrl', 'shift', 'alt', 'meta']) {
      if (control.endsWith(m)) return m;
    }
    return null;
  }

  static Set<String> _heldModifiers() {
    final k = HardwareKeyboard.instance;
    return {
      if (k.isControlPressed) 'ctrl',
      if (k.isShiftPressed) 'shift',
      if (k.isAltPressed) 'alt',
      if (k.isMetaPressed) 'meta',
    };
  }
}

class _PumpingHook implements KeyboardCaptureHook {
  _PumpingHook(this._input);

  final EditorInput _input;
  final HardwareKeyboardCaptureHook _inner = HardwareKeyboardCaptureHook();

  @override
  void install(bool Function(KeyEvent event) onKey) => _inner.install((event) {
    final handled = onKey(event);
    scheduleMicrotask(_input.pump);
    return handled;
  });

  @override
  void remove() => _inner.remove();
}

/// Rebound keys, kept with just_storage.
class _StoredOverrides implements InputOverrideStore {
  _StoredOverrides(this._storage);

  final JustStandardStorage _storage;

  @override
  Future<Map<String, dynamic>?> load(String key) async {
    final s = await _storage.read('input.$key');
    if (s == null) return null;
    try {
      return (jsonDecode(s) as Map).cast<String, dynamic>();
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(String key, Map<String, dynamic> json) => _storage.write('input.$key', jsonEncode(json));

  @override
  Future<void> clear(String key) => _storage.delete('input.$key');
}
