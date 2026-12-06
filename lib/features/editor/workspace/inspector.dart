import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/editor_panel.dart';
import '../editor_controller.dart';
import '../panels/ai_panels.dart';
import '../panels/clip_panels.dart';
import '../panels/color_panels.dart';
import '../panels/creative_panels.dart';
import '../panels/edit_panels.dart';
import '../panels/keyframe_graph.dart';

/// Which controls an inspector shows for the selected clip.
enum InspectorFocus { edit, colour, audio, effects, text }

/// Premiere-style Effect Controls: the selected clip's properties in
/// collapsible sections, chosen by [focus].
class EffectControls extends StatelessWidget {
  const EffectControls({super.key, required this.controller, required this.focus, this.empty});

  final EditorController controller;
  final InspectorFocus focus;

  /// Shown with nothing selected (default: a hint).
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    return SignalConsumer(
      signals: [controller.selection],
      builder: (context, _) {
        final clip = controller.selectedClip;
        if (clip == null) {
          return empty ??
              const PanelPlaceholder(
                icon: Icons.ads_click,
                title: 'Select a clip',
                message: 'Its controls show up here.',
              );
        }
        final asset = controller.assetOf(clip);
        final visual = clip.kind == ClipKind.solid || clip.kind.isOverlayOnly || (asset?.kind.isVisual ?? false);
        final hasAudio = asset?.hasAudio ?? false;
        final adjustment = clip.kind == ClipKind.adjustment;
        final sections = <Widget>[
          if (clip.kind == ClipKind.text && (focus == InspectorFocus.edit || focus == InspectorFocus.text))
            TextPanel(controller: controller),
          ...switch (focus) {
            InspectorFocus.edit => [
              if (visual && !adjustment) TransformPanel(controller: controller),
              if (visual) BlendPanel(controller: controller),
              if (visual && !clip.kind.isOverlayOnly) CropPanel(controller: controller),
              if (clip.kind == ClipKind.media || clip.kind == ClipKind.solid) SpeedPanel(controller: controller),
              if (hasAudio) VolumePanel(controller: controller),
              KeyframeGraphPanel(controller: controller),
            ],
            InspectorFocus.colour => [
              if (visual) ColorPanel(controller: controller),
              if (visual && !adjustment) KeyPanel(controller: controller),
              if (visual) MaskPanel(controller: controller, editOnOpen: false),
            ],
            InspectorFocus.audio => [
              if (hasAudio) VolumePanel(controller: controller),
              if (clip.kind == ClipKind.media) SpeedPanel(controller: controller),
              if (!adjustment) AiClipPanel(controller: controller),
            ],
            InspectorFocus.effects => [
              if (visual) EffectsPanel(controller: controller),
              if (visual) MaskPanel(controller: controller, editOnOpen: false),
              if (visual && !adjustment) KeyPanel(controller: controller),
              KeyframeGraphPanel(controller: controller),
            ],
            InspectorFocus.text => [
              if (clip.kind != ClipKind.text)
                const PanelPlaceholder(
                  icon: Icons.title,
                  title: 'Select a text or caption clip',
                  message: 'Its words and style show up here.',
                ),
            ],
          },
        ];
        return InspectorScope(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _ClipHeader(clip: clip, asset: asset),
              ...sections,
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }
}

class _ClipHeader extends StatelessWidget {
  const _ClipHeader({required this.clip, required this.asset});

  final Clip clip;
  final MediaAsset? asset;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kind = switch (clip.kind) {
      ClipKind.text => 'Text',
      ClipKind.sticker => 'Sticker',
      ClipKind.solid => 'Colour',
      ClipKind.adjustment => 'Adjustment layer',
      _ => switch (asset?.kind) {
        MediaKind.audio => 'Audio',
        MediaKind.image => 'Picture',
        _ => 'Video',
      },
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Palette.outline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clip.name.isEmpty ? (asset?.name ?? kind) : clip.name,
                  style: text.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '$kind · ${formatClock(clip.durationUs, tenths: true)}',
                  style: text.bodySmall?.copyWith(fontFeatures: tabularFigures),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
