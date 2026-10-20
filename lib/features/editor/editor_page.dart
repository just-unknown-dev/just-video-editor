import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart' hide Clip;

import '../../app/services.dart';
import '../../app/theme.dart';
import '../export/export_sheet.dart';
import '../library/library_page.dart' show RenameDialog;
import 'editor_controller.dart';
import 'editor_toolbar.dart';
import 'panels/ai_panels.dart';
import 'panels/clip_panels.dart';
import 'panels/color_panels.dart';
import 'panels/creative_panels.dart';
import 'panels/edit_panels.dart';
import 'panels/keyframe_graph.dart';
import 'panels/media_bin.dart';
import 'preview/preview_panel.dart';
import 'shortcuts/editor_input.dart';
import 'shortcuts/shortcuts_dialog.dart';
import 'timeline/timeline_view.dart';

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
          return wide ? _DesktopLayout(controller: c) : _PhoneLayout(controller: c);
        },
      ),
    );
  }
}

Future<void> _rename(BuildContext context, EditorController c) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => RenameDialog(initial: c.current.name),
  );
  if (name != null) c.rename(name);
}

class _ProjectTitle extends StatelessWidget {
  const _ProjectTitle({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<Project>(
      signal: controller.project,
      builder: (context, p, _) => InkWell(
        onTap: () => _rename(context, controller),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(
            p.name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _UndoRedo extends StatelessWidget {
  const _UndoRedo({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<HistoryInfo>(
      signal: controller.history,
      builder: (context, h, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: h.undoLabel == null ? 'Undo' : 'Undo ${h.undoLabel}',
            onPressed: h.canUndo ? controller.undo : null,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: h.redoLabel == null ? 'Redo' : 'Redo ${h.redoLabel}',
            onPressed: h.canRedo ? controller.redo : null,
            icon: const Icon(Icons.redo),
          ),
        ],
      ),
    );
  }
}

class _ExportButton extends StatelessWidget {
  const _ExportButton({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilledButton(
        onPressed: () async {
          await controller.pause();
          await controller.save();
          if (context.mounted) await ExportSheet.show(context, controller.current, controller.compilePlan);
        },
        child: const Text('Export'),
      ),
    );
  }
}

class _BusyIndicator extends StatelessWidget {
  const _BusyIndicator({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<bool>(
      signal: controller.busy,
      builder: (context, busy, _) => busy ? const LinearProgressIndicator(minHeight: 2) : const SizedBox(height: 2),
    );
  }
}

// -----------------------------------------------------------------------------
// Phone: preview on top, centred-playhead timeline, contextual toolbar.
// -----------------------------------------------------------------------------

class _PhoneLayout extends StatelessWidget {
  const _PhoneLayout({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _ProjectTitle(controller: controller),
        actions: [
          _UndoRedo(controller: controller),
          _MoreMenu(controller: controller),
          _ExportButton(controller: controller),
        ],
      ),
      body: Column(
        children: [
          _BusyIndicator(controller: controller),
          ReverseProgressBanner(controller: controller),
          AiTaskBanner(controller: controller),
          Expanded(flex: 11, child: PreviewPanel(controller: controller)),
          TransportBar(controller: controller),
          const Divider(),
          Expanded(flex: 9, child: TimelineView(controller: controller, fixedPlayhead: true)),
          SafeArea(top: false, child: EditorToolbar(controller: controller)),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Desktop / tablet: media bin | preview | inspector over a full timeline.
// -----------------------------------------------------------------------------

class _DesktopLayout extends StatelessWidget {
  const _DesktopLayout({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _ProjectTitle(controller: controller),
        actions: [
          _UndoRedo(controller: controller),
          _MoreMenu(controller: controller),
          const SizedBox(width: 8),
          _ExportButton(controller: controller),
        ],
      ),
      body: Column(
        children: [
          _BusyIndicator(controller: controller),
          ReverseProgressBanner(controller: controller),
          AiTaskBanner(controller: controller),
          Expanded(
            flex: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 280,
                  child: _Pane(child: MediaBin(controller: controller)),
                ),
                Expanded(
                  child: _Pane(
                    child: Column(
                      children: [
                        Expanded(child: PreviewPanel(controller: controller)),
                        TransportBar(controller: controller),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 340,
                  child: _Pane(child: _Inspector(controller: controller)),
                ),
              ],
            ),
          ),
          _TimelineToolRow(controller: controller),
          Expanded(flex: 4, child: TimelineView(controller: controller, fixedPlayhead: false, showTrackHeaders: true)),
        ],
      ),
    );
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _Inspector extends StatelessWidget {
  const _Inspector({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalConsumer(
      signals: [controller.selection],
      builder: (context, _) {
        final clip = controller.selectedClip;
        if (clip == null) {
          return ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text('Project', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              CanvasPanel(controller: controller),
              CaptionsPanel(controller: controller),
              SpeechPanel(controller: controller),
            ],
          );
        }
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                clip.name.isEmpty ? 'Clip' : clip.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (clip.kind == ClipKind.text) TextPanel(controller: controller),
            if (clip.kind != ClipKind.adjustment) TransformPanel(controller: controller),
            KeyframeGraphPanel(controller: controller),
            BlendPanel(controller: controller),
            if (!clip.kind.isOverlayOnly) CropPanel(controller: controller),
            ColorPanel(controller: controller),
            EffectsPanel(controller: controller),
            MaskPanel(controller: controller, editOnOpen: false),
            if (clip.kind != ClipKind.adjustment) KeyPanel(controller: controller),
            if (clip.kind == ClipKind.media || clip.kind == ClipKind.solid) SpeedPanel(controller: controller),
            VolumePanel(controller: controller),
            AiClipPanel(controller: controller),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

Future<void> _dialog(BuildContext context, Widget child) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
      child: SingleChildScrollView(child: child),
    ),
  ),
);

class _TimelineToolRow extends StatelessWidget {
  const _TimelineToolRow({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Palette.outline)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Split (S)',
            onPressed: controller.splitAtPlayhead,
            icon: const Icon(Icons.content_cut, size: 20),
          ),
          IconButton(
            tooltip: 'Delete (Del)',
            onPressed: controller.deleteSelection,
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
          IconButton(
            tooltip: 'Ripple delete (Shift+Del)',
            onPressed: () => controller.deleteSelection(ripple: true),
            icon: const Icon(Icons.playlist_remove, size: 20),
          ),
          IconButton(
            tooltip: 'Duplicate (Ctrl+D)',
            onPressed: controller.duplicateSelection,
            icon: const Icon(Icons.copy_all_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Add marker (M)',
            onPressed: controller.addMarkerAtPlayhead,
            icon: const Icon(Icons.bookmark_add_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Copy (Ctrl+C)',
            onPressed: controller.copySelection,
            icon: const Icon(Icons.content_copy, size: 20),
          ),
          IconButton(
            tooltip: 'Paste (Ctrl+V)',
            onPressed: controller.paste,
            icon: const Icon(Icons.content_paste, size: 20),
          ),
          IconButton(
            tooltip: 'Freeze frame',
            onPressed: controller.freezeFrame,
            icon: const Icon(Icons.ac_unit, size: 20),
          ),
          IconButton(
            tooltip: 'Reverse',
            onPressed: controller.reverseSelected,
            icon: const Icon(Icons.history, size: 20),
          ),
          IconButton(
            tooltip: 'Detach audio',
            onPressed: controller.detachAudio,
            icon: const Icon(Icons.call_split, size: 20),
          ),
          const VerticalDivider(indent: 10, endIndent: 10),
          IconButton(tooltip: 'Add text (T)', onPressed: controller.addText, icon: const Icon(Icons.title, size: 20)),
          IconButton(
            tooltip: 'Stickers',
            onPressed: () => _dialog(context, StickerPanel(controller: controller)),
            icon: const Icon(Icons.emoji_emotions_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Sounds',
            onPressed: () => _dialog(context, SoundLibraryPanel(controller: controller)),
            icon: const Icon(Icons.library_music_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Voice-over',
            onPressed: () => _dialog(context, VoiceOverPanel(controller: controller)),
            icon: const Icon(Icons.mic_none, size: 20),
          ),
          const VerticalDivider(indent: 10, endIndent: 10),
          ValueListenableBuilder<bool>(
            valueListenable: controller.settings.snapping,
            builder: (context, on, _) => IconButton(
              tooltip: 'Snapping',
              isSelected: on,
              onPressed: () => controller.settings.snapping.value = !on,
              icon: Icon(Icons.align_horizontal_center, size: 20, color: on ? Palette.snap : null),
            ),
          ),
          const Spacer(),
          const Icon(Icons.zoom_out, size: 18, color: Palette.textMuted),
          SizedBox(
            width: 180,
            child: SignalBuilder<double>(
              signal: controller.pixelsPerSecond,
              builder: (context, pps, _) => Slider(
                value: (pps.clamp(1, 1200)).toDouble(),
                min: 1,
                max: 1200,
                onChanged: (v) => controller.pixelsPerSecond.value = v,
              ),
            ),
          ),
          const Icon(Icons.zoom_in, size: 18, color: Palette.textMuted),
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

/// Editor settings and tools that are not editing actions.
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final proxies = controller.proxies;
    return ListenableBuilder(
      listenable: Listenable.merge([proxies.enabled, proxies.making]),
      builder: (context, _) {
        final making = proxies.making.value;
        final progress = making.isEmpty ? null : making.values.fold<double>(0, (a, b) => a + b) / making.length;
        return PopupMenuButton<String>(
          tooltip: 'More',
          icon: Badge(isLabelVisible: making.isNotEmpty, smallSize: 8, child: const Icon(Icons.more_vert)),
          onSelected: (v) {
            switch (v) {
              case 'proxies':
                proxies.enabled.value = !proxies.enabled.value;
              case 'shortcuts':
                ShortcutsDialog.show(context);
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: 'proxies',
              checked: proxies.enabled.value,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Edit with proxies'),
                subtitle: Text(
                  progress != null
                      ? 'Making ${making.length} proxy file${making.length == 1 ? '' : 's'}… ${(progress * 100).round()}%'
                      : 'Smoother playback of large videos. Exports use the originals.',
                ),
              ),
            ),
            const PopupMenuItem(
              value: 'shortcuts',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.keyboard_outlined),
                title: Text('Keyboard shortcuts'),
              ),
            ),
          ],
        );
      },
    );
  }
}
