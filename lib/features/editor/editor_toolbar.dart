import 'package:flutter/material.dart' hide Clip;
import 'package:just_colours/just_colours.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../../app/theme.dart';
import 'color_editing.dart';
import 'editor_controller.dart';
import 'panels/ai_panels.dart';
import 'panels/clip_panels.dart';
import 'panels/color_panels.dart';
import 'panels/creative_panels.dart';
import 'panels/edit_panels.dart';
import 'panels/keyframe_graph.dart';

class ToolItem {
  const ToolItem(this.icon, this.label, this.onTap, {this.enabled = true});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
}

/// Phone bottom bar: project tools with nothing selected, clip tools otherwise.
class EditorToolbar extends StatelessWidget {
  const EditorToolbar({super.key, required this.controller});

  final EditorController controller;

  Future<void> _sheet(BuildContext context, Widget child) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.black26,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.6),
    builder: (_) => SafeArea(child: SingleChildScrollView(child: child)),
  );

  /// A sheet that leaves the preview interactive (for on-canvas editing).
  void _openSheet(BuildContext context, Widget child) {
    Scaffold.of(context).showBottomSheet(
      (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
              ),
              Flexible(child: SingleChildScrollView(child: child)),
            ],
          ),
        ),
      ),
      backgroundColor: Palette.surface,
    );
  }

  List<ToolItem> _projectTools(BuildContext context) => [
    ToolItem(Icons.video_library_outlined, 'Media', () => controller.importMedia(MediaPickRequest.visual)),
    ToolItem(Icons.title, 'Text', () {
      controller.addText();
      _sheet(context, TextPanel(controller: controller));
    }),
    ToolItem(Icons.emoji_emotions_outlined, 'Stickers', () => _sheet(context, StickerPanel(controller: controller))),
    ToolItem(Icons.library_music_outlined, 'Sounds', () => _sheet(context, SoundLibraryPanel(controller: controller))),
    ToolItem(Icons.mic_none, 'Voice-over', () => _sheet(context, VoiceOverPanel(controller: controller))),
    ToolItem(Icons.closed_caption_outlined, 'Captions', () => _sheet(context, CaptionsPanel(controller: controller))),
    ToolItem(Icons.record_voice_over_outlined, 'Speech', () => _sheet(context, SpeechPanel(controller: controller))),
    ToolItem(Icons.music_note_outlined, 'Audio', () => controller.importMedia(MediaPickRequest.audioOnly)),
    ToolItem(
      Icons.picture_in_picture_alt_outlined,
      'Overlay',
      () => controller.importMedia(MediaPickRequest.visual, asOverlay: true),
    ),
    ToolItem(Icons.tune, 'Adjust', () {
      controller.addAdjustmentLayer();
      _sheet(context, ColorPanel(controller: controller));
    }),
    ToolItem(Icons.format_color_fill, 'Solid', () async {
      final picked = await ColourQuickPickerDialog.show(context, initialColor: Palette.accent, title: 'Colour card');
      if (picked != null) controller.addSolid(picked.toARGB32() | 0xFF000000);
    }),
    ToolItem(Icons.aspect_ratio, 'Canvas', () => _sheet(context, CanvasPanel(controller: controller))),
    ToolItem(Icons.bookmark_add_outlined, 'Marker', controller.addMarkerAtPlayhead),
    if (controller.hasClipboard.value) ToolItem(Icons.content_paste, 'Paste', controller.paste),
  ];

  List<ToolItem> _clipTools(BuildContext context, Clip clip, MediaAsset? asset) {
    final adjustment = clip.kind == ClipKind.adjustment;
    final visual = clip.kind == ClipKind.solid || clip.kind.isOverlayOnly || (asset?.kind.isVisual ?? false);
    final hasAudio = asset?.hasAudio ?? false;
    final still = clip.kind == ClipKind.solid || clip.kind.isOverlayOnly || (asset?.isStill ?? false);
    final video = asset?.kind == MediaKind.video;
    final onVideoTrack = controller.selectedTrack?.kind == TrackKind.video;
    return [
      if (clip.kind == ClipKind.text)
        ToolItem(Icons.edit_note, 'Edit text', () => _sheet(context, TextPanel(controller: controller))),
      ToolItem(Icons.content_cut, 'Split', controller.splitAtPlayhead),
      ToolItem(Icons.speed, 'Speed', () => _sheet(context, SpeedPanel(controller: controller)), enabled: !still),
      ToolItem(
        Icons.volume_up_outlined,
        'Volume',
        () => _sheet(context, VolumePanel(controller: controller)),
        enabled: hasAudio,
      ),
      ToolItem(
        Icons.auto_fix_high,
        'AI',
        () => _sheet(context, AiClipPanel(controller: controller)),
        enabled: !adjustment,
      ),
      ToolItem(
        Icons.palette_outlined,
        'Colour',
        () => _sheet(context, ColorPanel(controller: controller)),
        enabled: visual,
      ),
      ToolItem(
        Icons.auto_awesome_outlined,
        'Effects',
        () => _sheet(context, EffectsPanel(controller: controller)),
        enabled: visual,
      ),
      ToolItem(Icons.gradient, 'Mask', () => _openSheet(context, MaskPanel(controller: controller)), enabled: visual),
      ToolItem(
        Icons.filter_center_focus,
        'Key',
        () => _sheet(context, KeyPanel(controller: controller)),
        enabled: visual && !adjustment,
      ),
      ToolItem(
        Icons.layers_outlined,
        adjustment ? 'Opacity' : 'Blend',
        () => _sheet(context, BlendPanel(controller: controller)),
        enabled: visual,
      ),
      ToolItem(
        Icons.open_with,
        'Transform',
        () => _sheet(context, TransformPanel(controller: controller)),
        enabled: visual && !adjustment,
      ),
      ToolItem(
        Icons.crop,
        'Crop',
        () => _sheet(context, CropPanel(controller: controller)),
        enabled: visual && !clip.kind.isOverlayOnly,
      ),
      ToolItem(
        Icons.show_chart,
        'Keyframes',
        () => _sheet(context, KeyframeGraphPanel(controller: controller)),
        enabled: visual || hasAudio,
      ),
      ToolItem(Icons.ac_unit, 'Freeze', controller.freezeFrame, enabled: video),
      ToolItem(
        Icons.history,
        clip.reversedFrom == null ? 'Reverse' : 'Unreverse',
        controller.reverseSelected,
        enabled: video,
      ),
      ToolItem(
        Icons.call_split,
        'Detach audio',
        controller.detachAudio,
        enabled: video && hasAudio && !clip.muted && onVideoTrack,
      ),
      ToolItem(Icons.content_copy, 'Copy', controller.copySelection),
      ToolItem(Icons.copy_all_outlined, 'Duplicate', controller.duplicateSelection),
      ToolItem(
        clip.muted ? Icons.volume_off : Icons.volume_mute_outlined,
        clip.muted ? 'Unmute' : 'Mute',
        controller.toggleMute,
        enabled: hasAudio,
      ),
      ToolItem(Icons.delete_outline, 'Delete', controller.deleteSelection),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return SignalConsumer(
      signals: [controller.selection, controller.project, controller.hasClipboard],
      builder: (context, _) {
        final clip = controller.selectedClip;
        final multi = controller.selection.value.length > 1;
        final items = multi
            ? [
                ToolItem(Icons.content_cut, 'Split', controller.splitAtPlayhead),
                ToolItem(Icons.delete_outline, 'Delete', controller.deleteSelection),
              ]
            : clip == null
            ? _projectTools(context)
            : _clipTools(context, clip, controller.assetOf(clip));
        return Container(
          height: 72,
          decoration: const BoxDecoration(
            color: Palette.surface,
            border: Border(top: BorderSide(color: Palette.outline)),
          ),
          child: Row(
            children: [
              if (clip != null || multi)
                IconButton(
                  tooltip: 'Done',
                  onPressed: () => controller.select(null),
                  icon: const Icon(Icons.keyboard_double_arrow_down),
                ),
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  children: [for (final item in items) _ToolButton(item)],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton(this.item);

  final ToolItem item;

  @override
  Widget build(BuildContext context) {
    final color = item.enabled ? Colors.white : Palette.textMuted.withValues(alpha: 0.5);
    return InkWell(
      onTap: item.enabled ? item.onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 68,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(item.icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(item.label, style: TextStyle(fontSize: 11, color: color), maxLines: 1),
          ],
        ),
      ),
    );
  }
}
