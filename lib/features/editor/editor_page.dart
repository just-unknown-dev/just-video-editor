import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart' hide Clip;

import '../../app/services.dart';
import '../../app/theme.dart';
import 'editor_controller.dart';
import 'editor_toolbar.dart';
import 'panels/ai_panels.dart';
import 'panels/edit_panels.dart';
import 'preview/preview_panel.dart';
import 'shortcuts/editor_input.dart';
import 'timeline/timeline_view.dart';
import 'workspace/editor_chrome.dart';
import 'workspace/monitors.dart';
import 'workspace/wide_editor.dart';

class EditorPage extends StatefulWidget {
  const EditorPage({super.key, required this.project});

  final Project project;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  EditorController? _controller;
  StreamSubscription<String>? _notices;
  Object? _error;

  @override
  void initState() {
    super.initState();
    EditorController.open(widget.project).then((c) {
      if (!mounted) {
        unawaited(c.dispose());
        return;
      }
      _notices = c.notices.listen((m) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(milliseconds: 1600)));
      });
      setState(() => _controller = c);
    }, onError: (Object e) => setState(() => _error = e));
  }

  @override
  void dispose() {
    unawaited(_notices?.cancel());
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) {
      return Scaffold(
        body: Center(
          child: _error == null ? const CircularProgressIndicator() : Text('Could not open the editor: $_error'),
        ),
      );
    }
    return _EditorShortcuts(
      controller: c,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900 && constraints.maxHeight >= 520;
          return wide ? WideEditor(controller: c) : _PhoneLayout(controller: c);
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Phones (and narrow windows): preview on top, a centred-playhead timeline,
// and a contextual tool bar at the bottom.
// -----------------------------------------------------------------------------

class _PhoneLayout extends StatelessWidget {
  const _PhoneLayout({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.surface,
      appBar: AppBar(
        titleSpacing: 0,
        title: ProjectTitle(controller: controller),
        actions: [
          UndoRedoButtons(controller: controller),
          EditorMoreMenu(controller: controller),
          Padding(
            padding: const EdgeInsets.only(right: 10, left: 4),
            child: ExportButton(controller: controller, compact: true),
          ),
        ],
      ),
      body: Column(
        children: [
          BusyIndicator(controller: controller),
          ReverseProgressBanner(controller: controller),
          AiTaskBanner(controller: controller),
          Expanded(
            flex: 11,
            child: ColoredBox(
              color: Palette.monitor,
              child: PreviewPanel(controller: controller),
            ),
          ),
          SignalBuilder<Project>(
            signal: controller.project,
            builder: (context, project, _) => MonitorTransport(
              position: controller.playheadUs,
              playing: controller.playing,
              durationUs: () => project.durationUs,
              frameRate: () => project.settings.frameRate,
              onPlay: controller.togglePlay,
              onStep: controller.stepFrames,
              onSeek: controller.seek,
            ),
          ),
          Expanded(
            flex: 9,
            child: ColoredBox(
              color: Palette.timeline,
              child: TimelineView(controller: controller, fixedPlayhead: true),
            ),
          ),
          SafeArea(top: false, child: EditorToolbar(controller: controller)),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Keyboard shortcuts (desktop, web, hardware keyboards on tablets).
// -----------------------------------------------------------------------------

class _EditorShortcuts extends StatefulWidget {
  const _EditorShortcuts({required this.controller, required this.child});

  final EditorController controller;
  final Widget child;

  @override
  State<_EditorShortcuts> createState() => _EditorShortcutsState();
}

/// Keys go to the shared [EditorInput] (rebindable just_inputs actions);
/// the shortcuts they run act on the editor. Keys typed into a text field
/// are left to it.
class _EditorShortcutsState extends State<_EditorShortcuts> {
  final _input = service<EditorInput>();

  bool get _typing => FocusManager.instance.primaryFocus?.context?.widget is EditableText;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final fired = _input.handle(event);
    if (_typing || fired.isEmpty) return KeyEventResult.ignored;
    fired.forEach(_run);
    return KeyEventResult.handled;
  }

  void _run(String shortcut) {
    final c = widget.controller;
    switch (shortcut) {
      case 'playPause':
        unawaited(c.togglePlay());
      case 'pause':
        unawaited(c.pause());
      case 'play':
        unawaited(c.play());
      case 'split':
        c.splitAtPlayhead();
      case 'delete':
        c.deleteSelection();
      case 'rippleDelete':
        c.deleteSelection(ripple: true);
      case 'undo':
        c.undo();
      case 'redo':
        c.redo();
      case 'duplicate':
        c.duplicateSelection();
      case 'copy':
        c.copySelection();
      case 'paste':
        c.paste();
      case 'selectAll':
        c.selectAll();
      case 'deselect':
        c.select(null);
      case 'frameBack':
        c.stepFrames(-1);
      case 'frameForward':
        c.stepFrames(1);
      case 'secondBack':
        c.seek(c.playheadUs.value - usPerSecond);
      case 'secondForward':
        c.seek(c.playheadUs.value + usPerSecond);
      case 'goToStart':
        c.seek(0);
      case 'goToEnd':
        c.seek(c.durationUs);
      case 'marker':
        c.addMarkerAtPlayhead();
      case 'addText':
        c.addText();
      case 'zoomIn':
        c.pixelsPerSecond.value = (c.pixelsPerSecond.value * 1.25).clamp(1, 1200);
      case 'zoomOut':
        c.pixelsPerSecond.value = (c.pixelsPerSecond.value / 1.25).clamp(1, 1200);
      case 'markIn':
        c.source.markIn();
      case 'markOut':
        c.source.markOut();
      case 'insertSource':
        c.editFromSource(SourceEditMode.insert);
      case 'overwriteSource':
        c.editFromSource(SourceEditMode.overwrite);
      case 'workspace1' || 'workspace2' || 'workspace3' || 'workspace4' || 'workspace5':
        c.settings.workspace.value = Workspace.values[int.parse(shortcut.substring(9)) - 1].name;
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _onKey,
    onFocusChange: (focused) {
      if (!focused && FocusManager.instance.primaryFocus == null) _input.releaseAll();
    },
    child: widget.child,
  );
}
