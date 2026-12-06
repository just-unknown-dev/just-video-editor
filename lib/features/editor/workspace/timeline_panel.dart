import 'dart:math' as math;

import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/adaptive_panel.dart';
import '../../../widgets/editor_panel.dart';
import '../editor_controller.dart';
import '../panels/creative_panels.dart';
import '../timeline/timeline_view.dart';

/// The timeline with its tool row (timecode, edit tools, snapping, zoom).
class TimelinePanel extends StatelessWidget {
  const TimelinePanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return EditorPanel(
      id: 'timeline',
      tabs: [
        PanelTab(
          'Timeline',
          (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ToolRow(controller: controller),
              Expanded(child: TimelineView(controller: controller, fixedPlayhead: false, showTrackHeaders: true)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final text = Theme.of(context).textTheme;
    Widget divider() =>
        Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 6), color: Palette.outline);
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Palette.outline)),
      ),
      child: Row(
        children: [
          SignalBuilder2<int, Project>(
            signal1: c.playheadUs,
            signal2: c.project,
            builder: (context, t, project, _) => Text(
              formatTimecode(t, project.settings.frameRate),
              style: text.titleMedium?.copyWith(
                color: Palette.accentText,
                fontWeight: FontWeight.w600,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          divider(),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  PanelIconButton(
                    icon: Icons.content_cut,
                    tooltip: 'Split at playhead (S)',
                    onPressed: c.splitAtPlayhead,
                  ),
                  PanelIconButton(icon: Icons.delete_outline, tooltip: 'Delete (Del)', onPressed: c.deleteSelection),
                  PanelIconButton(
                    icon: Icons.playlist_remove,
                    tooltip: 'Ripple delete (Shift+Del)',
                    onPressed: () => c.deleteSelection(ripple: true),
                  ),
                  PanelIconButton(
                    icon: Icons.copy_all_outlined,
                    tooltip: 'Duplicate (Ctrl+D)',
                    onPressed: c.duplicateSelection,
                  ),
                  PanelIconButton(icon: Icons.content_copy, tooltip: 'Copy (Ctrl+C)', onPressed: c.copySelection),
                  PanelIconButton(icon: Icons.content_paste, tooltip: 'Paste (Ctrl+V)', onPressed: c.paste),
                  divider(),
                  PanelIconButton(
                    icon: Icons.bookmark_add_outlined,
                    tooltip: 'Add marker (M)',
                    onPressed: c.addMarkerAtPlayhead,
                  ),
                  PanelIconButton(icon: Icons.ac_unit, tooltip: 'Freeze frame', onPressed: c.freezeFrame),
                  PanelIconButton(icon: Icons.history, tooltip: 'Reverse', onPressed: c.reverseSelected),
                  PanelIconButton(icon: Icons.call_split, tooltip: 'Detach audio', onPressed: c.detachAudio),
                  divider(),
                  PanelIconButton(icon: Icons.title, tooltip: 'Add text (T)', onPressed: c.addText),
                  PanelIconButton(
                    icon: Icons.emoji_emotions_outlined,
                    tooltip: 'Stickers',
                    onPressed: () => showAdaptivePanel<void>(
                      context,
                      title: 'Stickers',
                      builder: (_) => StickerPanel(controller: c),
                    ),
                  ),
                  PanelIconButton(
                    icon: Icons.mic_none,
                    tooltip: 'Voice-over',
                    onPressed: () => showAdaptivePanel<void>(
                      context,
                      title: 'Voice-over',
                      builder: (_) => VoiceOverPanel(controller: c),
                    ),
                  ),
                ],
              ),
            ),
          ),
          divider(),
          ValueListenableBuilder<bool>(
            valueListenable: c.settings.snapping,
            builder: (context, on, _) => PanelIconButton(
              icon: Icons.align_horizontal_center,
              tooltip: on ? 'Snapping on' : 'Snapping off',
              selected: on,
              onPressed: () => c.settings.snapping.value = !on,
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.zoom_out, size: 16, color: Palette.textMuted),
          SizedBox(
            width: 140,
            child: SignalBuilder<double>(
              signal: c.pixelsPerSecond,
              // Zoom is logarithmic: each step scales by the same factor.
              builder: (context, pps, _) => Slider(
                value: math.log(pps.clamp(1, 1200)),
                max: math.log(1200),
                onChanged: (v) => c.pixelsPerSecond.value = math.exp(v),
              ),
            ),
          ),
          Icon(Icons.zoom_in, size: 16, color: Palette.textMuted),
        ],
      ),
    );
  }
}
