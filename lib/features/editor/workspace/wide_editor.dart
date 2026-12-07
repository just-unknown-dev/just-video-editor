import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/editor_panel.dart';
import '../../../widgets/split_view.dart';
import '../editor_controller.dart';
import '../panels/ai_panels.dart';
import '../panels/clip_panels.dart';
import '../panels/creative_panels.dart';
import '../panels/edit_panels.dart';
import '../panels/generate_video_panel.dart';
import '../panels/media_bin.dart';
import 'editor_chrome.dart';
import 'inspector.dart';
import 'monitors.dart';
import 'timeline_panel.dart';

/// Tablets, desktops and the web: a header with the workspace tabs over
/// resizable panels (Premiere Pro's layout). Each workspace arranges the
/// panels for its kind of work and remembers its splits.
class WideEditor extends StatefulWidget {
  const WideEditor({super.key, required this.controller});

  final EditorController controller;

  @override
  State<WideEditor> createState() => _WideEditorState();
}

class _WideEditorState extends State<WideEditor> {
  EditorController get c => widget.controller;

  // Kept across workspace switches (reparented, not rebuilt).
  late final Widget _timeline = TimelinePanel(key: GlobalKey(), controller: c);
  late final Widget _monitors = _Monitors(key: GlobalKey(), controller: c);

  Widget _scroll(Widget child) => SingleChildScrollView(child: child);

  Widget _left(Workspace w) {
    PanelTab project() => PanelTab(
      'Project',
      (_) => MediaBin(controller: c, onOpenSource: () => EditorPanel.show('monitors', 'Source')),
      actions: (_) => mediaBinActions(c),
    );
    PanelTab sounds() => PanelTab('Sounds', (_) => _scroll(SoundLibraryPanel(controller: c)));
    PanelTab stickers() => PanelTab('Stickers', (_) => _scroll(StickerPanel(controller: c)));
    PanelTab aiVideo() => PanelTab('AI video', (_) => _scroll(GenerateVideoPanel(controller: c)), beta: true);
    final tabs = switch (w) {
      Workspace.edit => [project(), sounds(), stickers(), aiVideo()],
      Workspace.colour => [project()],
      Workspace.audio => [sounds(), PanelTab('Voice-over', (_) => _scroll(VoiceOverPanel(controller: c))), project()],
      Workspace.effects => [project(), stickers()],
      Workspace.captions => [
        PanelTab('Captions', (_) => _scroll(CaptionsPanel(controller: c))),
        PanelTab('Speech', (_) => _scroll(SpeechPanel(controller: c))),
        project(),
      ],
    };
    return EditorPanel(id: '${w.name}.left', tabs: tabs);
  }

  Widget _right(Workspace w) {
    Widget canvas() => InspectorScope(
      child: ListView(children: [CanvasPanel(controller: c)]),
    );
    final tabs = switch (w) {
      Workspace.edit => [
        PanelTab('Effect controls', (_) => EffectControls(controller: c, focus: InspectorFocus.edit, empty: canvas())),
        PanelTab('AI tools', (_) => _scroll(AiClipPanel(controller: c))),
        PanelTab('Canvas', (_) => canvas()),
      ],
      Workspace.colour => [PanelTab('Colour', (_) => EffectControls(controller: c, focus: InspectorFocus.colour))],
      Workspace.audio => [
        PanelTab('Audio', (_) => EffectControls(controller: c, focus: InspectorFocus.audio)),
        PanelTab('Speech', (_) => _scroll(SpeechPanel(controller: c))),
      ],
      Workspace.effects => [
        PanelTab('Effect controls', (_) => EffectControls(controller: c, focus: InspectorFocus.effects)),
      ],
      Workspace.captions => [PanelTab('Text', (_) => EffectControls(controller: c, focus: InspectorFocus.text))],
    };
    return EditorPanel(id: '${w.name}.right', tabs: tabs);
  }

  static const _columns = {
    Workspace.edit: [0.22, 0.53, 0.25],
    Workspace.colour: [0.17, 0.53, 0.30],
    Workspace.audio: [0.22, 0.53, 0.25],
    Workspace.effects: [0.2, 0.52, 0.28],
    Workspace.captions: [0.25, 0.5, 0.25],
  };

  static const _rows = {
    Workspace.edit: [0.6, 0.4],
    Workspace.colour: [0.66, 0.34],
    Workspace.audio: [0.5, 0.5],
    Workspace.effects: [0.6, 0.4],
    Workspace.captions: [0.6, 0.4],
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: c.settings.workspace,
      builder: (context, name, _) {
        final w = Workspace.byName(name);
        return Scaffold(
          backgroundColor: Palette.background,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(controller: c, workspace: w),
                BusyIndicator(controller: c),
                ReverseProgressBanner(controller: c),
                AiTaskBanner(controller: c),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                    child: SplitView(
                      key: ValueKey('rows.${w.name}'),
                      axis: Axis.vertical,
                      storageKey: 'ws.${w.name}.rows',
                      initial: _rows[w]!,
                      minSizes: const [220, 150],
                      children: [
                        SplitView(
                          key: ValueKey('columns.${w.name}'),
                          axis: Axis.horizontal,
                          storageKey: 'ws.${w.name}.columns',
                          initial: _columns[w]!,
                          minSizes: const [200, 320, 250],
                          children: [_left(w), _monitors, _right(w)],
                        ),
                        _timeline,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller, required this.workspace});

  final EditorController controller;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 1180;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Palette.surface,
        border: Border(bottom: BorderSide(color: Palette.outline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Projects',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: 2),
                const BrandMark(),
                const SizedBox(width: 6),
                Flexible(child: ProjectTitle(controller: controller)),
              ],
            ),
          ),
          WorkspaceSwitcher(
            current: workspace,
            iconsOnly: narrow,
            onChanged: (w) => controller.settings.workspace.value = w.name,
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                UndoRedoButtons(controller: controller),
                EditorMoreMenu(controller: controller),
                const SizedBox(width: 6),
                ExportButton(controller: controller),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Source and Program side by side when there is room and something is in
/// the Source monitor; otherwise one panel with both as tabs.
class _Monitors extends StatelessWidget {
  const _Monitors({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SignalBuilder<MediaAsset?>(
        signal: controller.source.asset,
        builder: (context, asset, _) {
          final program = PanelTab('Program', (_) => ProgramMonitor(controller: controller));
          final source = PanelTab(
            'Source',
            (_) => SourceMonitorView(controller: controller),
            actions: asset == null
                ? null
                : (_) => [
                    PanelIconButton(icon: Icons.close, tooltip: 'Close source', onPressed: controller.source.close),
                  ],
          );
          if (asset != null && constraints.maxWidth >= 860) {
            return SplitView(
              axis: Axis.horizontal,
              storageKey: 'monitors',
              initial: const [0.5, 0.5],
              minSizes: const [280, 280],
              children: [
                EditorPanel(id: 'monitors.source', tabs: [source]),
                EditorPanel(id: 'monitors.program', tabs: [program]),
              ],
            );
          }
          return EditorPanel(id: 'monitors', tabs: [program, source]);
        },
      ),
    );
  }
}
