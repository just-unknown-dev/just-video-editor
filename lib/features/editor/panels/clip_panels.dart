import 'dart:math' as math;

import 'package:just_colours/just_colours.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../library/library_page.dart' show AspectTile;
import '../editor_controller.dart';
import 'edit_panels.dart';

/// Rebuilds [builder] with the selected clip whenever it or the playhead
/// change (during playback only a few times a second; see
/// [EditorController.panelTimeUs]).
class SelectedClipBuilder extends StatelessWidget {
  const SelectedClipBuilder({super.key, required this.controller, required this.builder, this.empty});

  final EditorController controller;
  final Widget Function(BuildContext context, Clip clip, MediaAsset? asset) builder;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    return SignalConsumer(
      signals: [controller.project, controller.selection, controller.panelTimeUs],
      builder: (context, _) {
        final clip = controller.selectedClip;
        if (clip == null) {
          return empty ??
              Padding(
                padding: EdgeInsets.all(24),
                child: Text('Select a clip', style: TextStyle(color: Palette.textMuted)),
              );
        }
        return builder(context, clip, controller.assetOf(clip));
      },
    );
  }
}

/// Marks panels shown in a side inspector, where their sections collapse
/// (twirl-downs, as in Premiere's Effect Controls).
class InspectorScope extends InheritedWidget {
  const InspectorScope({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<InspectorScope>() != null;

  @override
  bool updateShouldNotify(InspectorScope oldWidget) => false;
}

class PanelSection extends StatefulWidget {
  const PanelSection({super.key, required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  /// Collapsed sections by title, kept while the app runs.
  static final Set<String> _collapsed = {};

  @override
  State<PanelSection> createState() => _PanelSectionState();
}

class _PanelSectionState extends State<PanelSection> {
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (!InspectorScope.of(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(widget.title, style: text.titleSmall?.copyWith(color: Palette.textMuted)),
                ),
                ?widget.trailing,
              ],
            ),
            const SizedBox(height: 6),
            widget.child,
          ],
        ),
      );
    }
    final open = !PanelSection._collapsed.contains(widget.title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() {
            if (!PanelSection._collapsed.remove(widget.title)) PanelSection._collapsed.add(widget.title);
          }),
          child: Container(
            height: 32,
            padding: const EdgeInsets.only(left: 6, right: 6),
            decoration: BoxDecoration(
              color: Palette.surfaceHigh,
              border: Border(bottom: BorderSide(color: Palette.outline)),
            ),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(Icons.chevron_right, size: 16, color: Palette.textMuted),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(widget.title, style: text.titleSmall, overflow: TextOverflow.ellipsis),
                ),
                ?widget.trailing,
              ],
            ),
          ),
        ),
        if (open) Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 10), child: widget.child),
      ],
    );
  }
}

/// Labelled slider that coalesces a drag into one undo step.
class ValueSlider extends StatelessWidget {
  const ValueSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.controller,
    this.format,
    this.defaultValue,
    this.keyframed = false,
    this.onKeyframe,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final EditorController controller;
  final String Function(double v)? format;
  final double? defaultValue;

  /// Whether a keyframe sits under the playhead.
  final bool keyframed;
  final VoidCallback? onKeyframe;

  @override
  Widget build(BuildContext context) {
    final shown = value.clamp(min, max).toDouble();
    return Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: Palette.textMuted),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: Slider(
            value: shown,
            min: min,
            max: max,
            onChanged: onChanged,
            onChangeEnd: (_) => controller.sealHistory(),
          ),
        ),
        GestureDetector(
          onDoubleTap: defaultValue == null
              ? null
              : () {
                  onChanged(defaultValue!);
                  controller.sealHistory();
                },
          child: SizedBox(
            width: 52,
            child: Text(
              format?.call(shown) ?? shown.toStringAsFixed(2),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        ),
        if (onKeyframe != null)
          IconButton(
            tooltip: keyframed ? 'Remove keyframe' : 'Add keyframe',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            onPressed: onKeyframe,
            icon: Icon(
              keyframed ? Icons.diamond : Icons.diamond_outlined,
              color: keyframed ? Palette.accentText : Palette.textMuted,
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Speed
// -----------------------------------------------------------------------------

class SpeedPanel extends StatelessWidget {
  const SpeedPanel({super.key, required this.controller});

  final EditorController controller;

  static const presets = [0.25, 0.5, 1.0, 1.5, 2.0, 4.0, 8.0];

  // Slider works on a log scale so 0.1x..100x is usable.
  static double _toSlider(double speed) => math.log(speed) / math.ln10;
  static double _fromSlider(double v) => math.pow(10, v).toDouble();

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: controller,
      builder: (context, clip, asset) {
        if (asset?.isStill ?? clip.kind == ClipKind.solid) {
          return PanelSection(
            title: 'Speed',
            child: Text(
              'Stills and colours have no speed; trim them instead.',
              style: TextStyle(color: Palette.textMuted),
            ),
          );
        }
        return PanelSection(
          title: 'Speed',
          child: Column(
            children: [
              ValueSlider(
                label: 'Speed',
                value: _toSlider(clip.speed),
                min: _toSlider(SetClipSpeed.minSpeed),
                max: _toSlider(SetClipSpeed.maxSpeed),
                defaultValue: 0,
                controller: controller,
                format: (v) => '${_fromSlider(v).toStringAsFixed(_fromSlider(v) < 10 ? 2 : 0)}x',
                onChanged: (v) => controller.setSpeed(double.parse(_fromSlider(v).toStringAsFixed(2))),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final p in presets)
                    ChoiceChip(
                      label: Text('${p}x'),
                      selected: (clip.speed - p).abs() < 0.001,
                      onSelected: (_) {
                        controller.setSpeed(p);
                        controller.sealHistory();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Curve', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 76,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    CurveTile(
                      label: 'None',
                      ramp: null,
                      selected: clip.speedRamp == null,
                      onTap: () => controller.setSpeedRamp(null),
                    ),
                    for (final ramp in SpeedRamp.presets)
                      CurveTile(
                        label: ramp.name,
                        ramp: ramp,
                        selected: clip.speedRamp == ramp,
                        onTap: () => controller.setSpeedRamp(ramp),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Duration ${formatClock(clip.durationUs, tenths: true)} · pitch is kept',
                style: TextStyle(fontSize: 12, color: Palette.textMuted),
              ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Volume & fades
// -----------------------------------------------------------------------------

class VolumePanel extends StatelessWidget {
  const VolumePanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: controller,
      builder: (context, clip, asset) {
        if (asset == null || !asset.hasAudio) {
          return PanelSection(
            title: 'Audio',
            child: Text('This clip has no sound.', style: TextStyle(color: Palette.textMuted)),
          );
        }
        final local = controller.localPlayhead(clip);
        final tolerance = controller.current.settings.frameRate.frameDurationUs ~/ 2;
        final maxFade = math.min(clip.durationUs / 2, 10.0 * usPerSecond);
        return PanelSection(
          title: 'Audio',
          trailing: TextButton.icon(
            onPressed: controller.toggleMute,
            icon: Icon(clip.muted ? Icons.volume_off : Icons.volume_up, size: 18),
            label: Text(clip.muted ? 'Muted' : 'Mute'),
          ),
          child: Column(
            children: [
              ValueSlider(
                label: 'Volume',
                value: clip.volume.at(local) * 100,
                min: 0,
                max: 400,
                defaultValue: 100,
                controller: controller,
                format: (v) => '${v.round()}%',
                onChanged: (v) => controller.setVolume(v / 100),
                keyframed: clip.volume.keyframeNear(local, toleranceUs: tolerance) != null,
                onKeyframe: () => controller.updateSelected((c) {
                  final k = c.volume.keyframeNear(local, toleranceUs: tolerance);
                  return c.copyWith(
                    volume: k != null
                        ? c.volume.removeKeyframeNear(local, toleranceUs: tolerance)
                        : c.volume.setKeyframe(local, c.volume.at(local)),
                  );
                }, label: 'Volume keyframe'),
              ),
              ValueSlider(
                label: 'Fade in',
                value: clip.fadeInUs / usPerSecond,
                min: 0,
                max: maxFade / usPerSecond,
                defaultValue: 0,
                controller: controller,
                format: (v) => '${v.toStringAsFixed(1)}s',
                onChanged: (v) => controller.setFades(fadeInUs: (v * usPerSecond).round()),
              ),
              ValueSlider(
                label: 'Fade out',
                value: clip.fadeOutUs / usPerSecond,
                min: 0,
                max: maxFade / usPerSecond,
                defaultValue: 0,
                controller: controller,
                format: (v) => '${v.toStringAsFixed(1)}s',
                onChanged: (v) => controller.setFades(fadeOutUs: (v * usPerSecond).round()),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (controller.selectedTrack?.kind == TrackKind.audio)
                      ActionChip(
                        avatar: const Icon(Icons.graphic_eq, size: 18),
                        label: const Text('Auto duck'),
                        onPressed: controller.autoDuckSelectedTrack,
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.music_note, size: 18),
                      label: const Text('Mark beats'),
                      onPressed: controller.markBeats,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Voice & effects', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final spec in EffectCatalog.audio)
                      FilterChip(
                        label: Text(spec.label),
                        selected: clip.effects.any((e) => e.type == spec.type),
                        onSelected: (_) {
                          final existing = clip.effects.where((e) => e.type == spec.type).firstOrNull;
                          if (existing != null) {
                            controller.removeEffect(existing.id);
                          } else {
                            controller.addEffect(spec);
                          }
                        },
                      ),
                  ],
                ),
              ),
              for (final effect in clip.effects)
                if (effect.spec case final spec? when spec.category.isAudio)
                  for (final p in spec.params)
                    ValueSlider(
                      label: '${spec.label} ${p.label.toLowerCase()}',
                      value: effect.param(p.key, local),
                      min: p.min,
                      max: p.max,
                      defaultValue: p.defaultValue,
                      controller: controller,
                      format: (v) => v.toStringAsFixed(p.max.abs() > 10 ? 0 : 2),
                      onChanged: (v) => controller.setEffectParam(effect.id, p.key, v),
                    ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Transform
// -----------------------------------------------------------------------------

class TransformPanel extends StatelessWidget {
  const TransformPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: controller,
      builder: (context, clip, asset) {
        if (asset != null && !asset.kind.isVisual) {
          return PanelSection(
            title: 'Transform',
            child: Text('Audio clips have no picture.', style: TextStyle(color: Palette.textMuted)),
          );
        }
        final t = clip.transform;
        final local = controller.localPlayhead(clip);
        final tolerance = controller.current.settings.frameRate.frameDurationUs ~/ 2;

        Widget row(
          String label,
          AnimatedValue value,
          ClipTransform Function(ClipTransform, AnimatedValue) set, {
          required double min,
          required double max,
          required double def,
          required String Function(double) format,
          double scale = 1,
        }) {
          return ValueSlider(
            label: label,
            value: value.at(local) * scale,
            min: min,
            max: max,
            defaultValue: def,
            controller: controller,
            format: format,
            onChanged: (v) => controller.updateTransform(
              (tr, l) => set(tr, value.withValueAt(l, v / scale)),
              coalesceKey: ('transform', clip.id, label),
            ),
            keyframed: value.keyframeNear(local, toleranceUs: tolerance) != null,
            onKeyframe: () => controller.updateTransform((tr, l) {
              final k = value.keyframeNear(l, toleranceUs: tolerance);
              return set(
                tr,
                k != null ? value.removeKeyframeNear(l, toleranceUs: tolerance) : value.setKeyframe(l, value.at(l)),
              );
            }, coalesceKey: ('kf', clip.id, label, local)),
          );
        }

        return PanelSection(
          title: 'Transform',
          trailing: TextButton(
            onPressed: t.isIdentity ? null : () => controller.updateTransform((_, _) => ClipTransform.identity),
            child: const Text('Reset'),
          ),
          child: Column(
            children: [
              row(
                'Position X',
                t.x,
                (tr, v) => tr.copyWith(x: v),
                min: -100,
                max: 100,
                def: 0,
                scale: 50,
                format: (v) => v.toStringAsFixed(0),
              ),
              row(
                'Position Y',
                t.y,
                (tr, v) => tr.copyWith(y: v),
                min: -100,
                max: 100,
                def: 0,
                scale: 50,
                format: (v) => v.toStringAsFixed(0),
              ),
              row(
                'Scale',
                t.scale,
                (tr, v) => tr.copyWith(scale: v),
                min: 1,
                max: 400,
                def: 100,
                scale: 100,
                format: (v) => '${v.round()}%',
              ),
              row(
                'Rotation',
                t.rotation,
                (tr, v) => tr.copyWith(rotation: v),
                min: -180,
                max: 180,
                def: 0,
                format: (v) => '${v.round()}°',
              ),
              row(
                'Opacity',
                t.opacity,
                (tr, v) => tr.copyWith(opacity: v),
                min: 0,
                max: 100,
                def: 100,
                scale: 100,
                format: (v) => '${v.round()}%',
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  SegmentedButton<FitMode>(
                    segments: const [
                      ButtonSegment(value: FitMode.fit, label: Text('Fit')),
                      ButtonSegment(value: FitMode.fill, label: Text('Fill')),
                      ButtonSegment(value: FitMode.stretch, label: Text('Stretch')),
                    ],
                    selected: {t.fit},
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    onSelectionChanged: (s) => controller.updateTransform((tr, _) => tr.copyWith(fit: s.first)),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Flip horizontally',
                    isSelected: t.flipX,
                    onPressed: () => controller.updateTransform((tr, _) => tr.copyWith(flipX: !tr.flipX)),
                    icon: const Icon(Icons.flip),
                  ),
                  IconButton(
                    tooltip: 'Flip vertically',
                    isSelected: t.flipY,
                    onPressed: () => controller.updateTransform((tr, _) => tr.copyWith(flipY: !tr.flipY)),
                    icon: const RotatedBox(quarterTurns: 1, child: Icon(Icons.flip)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Effects
// -----------------------------------------------------------------------------

class EffectsPanel extends StatelessWidget {
  const EffectsPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: controller,
      builder: (context, clip, asset) {
        if (asset != null && !asset.kind.isVisual) {
          return PanelSection(
            title: 'Effects',
            child: Text('Effects apply to visual clips.', style: TextStyle(color: Palette.textMuted)),
          );
        }
        final local = controller.localPlayhead(clip);
        return PanelSection(
          title: 'Effects',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final spec in EffectCatalog.quickEffects)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          label: Text(spec.label),
                          selected: clip.effects.any((e) => e.type == spec.type),
                          onSelected: (on) {
                            final existing = clip.effects.where((e) => e.type == spec.type).firstOrNull;
                            if (existing != null) {
                              controller.removeEffect(existing.id);
                            } else {
                              controller.addEffect(spec);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
              for (final effect in clip.effects)
                if (effect.spec case final spec? when EffectCatalog.quickEffects.contains(spec))
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(spec.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                          ),
                          Switch(value: effect.enabled, onChanged: (_) => controller.toggleEffect(effect.id)),
                          IconButton(
                            tooltip: 'Remove',
                            onPressed: () => controller.removeEffect(effect.id),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ],
                      ),
                      for (final p in spec.params)
                        ValueSlider(
                          label: p.label,
                          value: effect.param(p.key, local),
                          min: p.min,
                          max: p.max,
                          defaultValue: p.defaultValue,
                          controller: controller,
                          format: (v) => v.toStringAsFixed(p.max.abs() > 10 ? 0 : 2),
                          onChanged: (v) => controller.setEffectParam(effect.id, p.key, v),
                        ),
                    ],
                  ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Canvas / project
// -----------------------------------------------------------------------------

class CanvasPanel extends StatelessWidget {
  const CanvasPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<Project>(
      signal: controller.project,
      builder: (context, project, _) {
        final s = project.settings;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelSection(
              title: 'Canvas',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in AspectPreset.values)
                    AspectTile(
                      preset: preset,
                      selected: preset.width == s.width && preset.height == s.height,
                      onTap: () => controller.setAspect(preset),
                    ),
                ],
              ),
            ),
            PanelSection(
              title: 'Background',
              child: Row(
                children: [
                  for (final color in const [0xFF000000, 0xFFFFFFFF, 0xFF1E293B, 0xFF7C5CFF, 0xFFF43F5E, 0xFF10B981])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _Swatch(
                        color: Color(color),
                        selected: s.backgroundColor == color,
                        onTap: () => controller.setBackground(color),
                      ),
                    ),
                  IconButton.filledTonal(
                    tooltip: 'Custom colour',
                    onPressed: () async {
                      final picked = await ColourQuickPickerDialog.show(
                        context,
                        initialColor: Color(s.backgroundColor),
                        title: 'Background',
                      );
                      if (picked != null) controller.setBackground(picked.toARGB32() | 0xFF000000);
                    },
                    icon: const Icon(Icons.palette_outlined),
                  ),
                ],
              ),
            ),
            PanelSection(
              title: 'Frame rate',
              child: Wrap(
                spacing: 8,
                children: [
                  for (final rate in FrameRate.common)
                    ChoiceChip(
                      label: Text('${rate.fps.round()}'),
                      selected: rate == s.frameRate,
                      onSelected: (_) => controller.setFrameRate(rate),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected, required this.onTap});

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? Palette.accent : Palette.outline, width: selected ? 3 : 1),
        ),
      ),
    );
  }
}
