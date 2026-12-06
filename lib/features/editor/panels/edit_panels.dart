import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../editor_controller.dart';
import 'clip_panels.dart';

/// Thumbnail of a speed curve (or "None").
class CurveTile extends StatelessWidget {
  const CurveTile({super.key, required this.label, required this.ramp, required this.selected, required this.onTap});

  final String label;
  final SpeedRamp? ramp;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 84,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: selected ? Palette.accentSoft : Palette.surfaceHigh,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? Palette.accent : Colors.transparent),
          ),
          child: Column(
            children: [
              Expanded(
                child: ramp == null
                    ? Icon(Icons.block, color: Palette.textMuted)
                    : CustomPaint(size: Size.infinite, painter: _RampPainter(ramp!)),
              ),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RampPainter extends CustomPainter {
  _RampPainter(this.ramp);

  final SpeedRamp ramp;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    const maxRate = 4.0;
    for (var i = 0; i <= 40; i++) {
      final f = i / 40;
      final rate = ramp.rateAt(f).clamp(0.05, maxRate);
      final y = size.height * (1 - (rate / maxRate));
      final x = size.width * f;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RampPainter old) => old.ramp != ramp;
}

// -----------------------------------------------------------------------------
// Crop
// -----------------------------------------------------------------------------

class CropPanel extends StatelessWidget {
  const CropPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: controller,
      builder: (context, clip, asset) {
        if (asset != null && !asset.kind.isVisual) {
          return PanelSection(
            title: 'Crop',
            child: Text('Audio clips have no picture.', style: TextStyle(color: Palette.textMuted)),
          );
        }
        final c = clip.crop;
        Widget edge(String label, double value, CropRect Function(double) set) => ValueSlider(
          label: label,
          value: value * 100,
          min: 0,
          max: 45,
          defaultValue: 0,
          controller: controller,
          format: (v) => '${v.round()}%',
          onChanged: (v) => controller.setCrop(set(v / 100)),
        );

        // Centre crop to a target aspect ratio, from the source's own shape.
        void cropTo(double ratio) {
          final sw = (asset?.displayWidth ?? 16).toDouble();
          final sh = (asset?.displayHeight ?? 9).toDouble();
          final source = sw / sh;
          if (ratio > source) {
            final keep = source / ratio;
            controller.setCrop(CropRect(top: (1 - keep) / 2, bottom: (1 - keep) / 2));
          } else {
            final keep = ratio / source;
            controller.setCrop(CropRect(left: (1 - keep) / 2, right: (1 - keep) / 2));
          }
          controller.sealHistory();
        }

        return PanelSection(
          title: 'Crop',
          trailing: TextButton(
            onPressed: c.isNone ? null : () => controller.setCrop(CropRect.none),
            child: const Text('Reset'),
          ),
          child: Column(
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final (label, ratio) in const [('1:1', 1.0), ('9:16', 9 / 16), ('16:9', 16 / 9), ('4:5', 0.8)])
                    ActionChip(label: Text(label), onPressed: () => cropTo(ratio)),
                ],
              ),
              edge('Left', c.left, (v) => c.copyWith(left: v)),
              edge('Right', c.right, (v) => c.copyWith(right: v)),
              edge('Top', c.top, (v) => c.copyWith(top: v)),
              edge('Bottom', c.bottom, (v) => c.copyWith(bottom: v)),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Transitions
// -----------------------------------------------------------------------------

IconData transitionIcon(TransitionType t) => switch (t) {
  TransitionType.dissolve => Icons.blur_on,
  TransitionType.dipBlack => Icons.brightness_3,
  TransitionType.pushLeft => Icons.arrow_back,
  TransitionType.pushRight => Icons.arrow_forward,
  TransitionType.pushUp => Icons.arrow_upward,
  TransitionType.pushDown => Icons.arrow_downward,
  TransitionType.zoomIn => Icons.zoom_in,
  TransitionType.zoomOut => Icons.zoom_out,
  TransitionType.spin => Icons.rotate_right,
};

/// Picks the transition into [clipId] (from the clip before it).
class TransitionPanel extends StatelessWidget {
  const TransitionPanel({super.key, required this.controller, required this.clipId});

  final EditorController controller;
  final String clipId;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<Project>(
      signal: controller.project,
      builder: (context, project, _) {
        final clip = project.clipById(clipId);
        if (clip == null) return const SizedBox.shrink();
        final current = clip.transitionIn;
        final duration = current?.durationUs ?? Transition.defaultDurationUs;
        return PanelSection(
          title: 'Transition',
          trailing: TextButton(
            onPressed: current == null ? null : () => controller.setTransition(clipId, null),
            child: const Text('Remove'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in TransitionType.values)
                    ChoiceChip(
                      avatar: Icon(transitionIcon(type), size: 18),
                      label: Text(type.label),
                      selected: current?.type == type,
                      onSelected: (_) {
                        controller.setTransition(clipId, Transition(type, duration));
                        controller.sealHistory();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ValueSlider(
                label: 'Duration',
                value: duration / usPerSecond,
                min: 0.1,
                max: 2,
                defaultValue: 0.5,
                controller: controller,
                format: (v) => '${v.toStringAsFixed(1)}s',
                onChanged: (v) => controller.setTransition(
                  clipId,
                  (current ?? const Transition(TransitionType.dissolve, Transition.defaultDurationUs)).copyWith(
                    durationUs: (v * usPerSecond).round(),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: current == null
                      ? null
                      : () {
                          controller.setTransition(clipId, current, applyToAll: true);
                          controller.sealHistory();
                        },
                  icon: const Icon(Icons.done_all, size: 18),
                  label: const Text('Apply to all cuts'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Shows reverse progress with a cancel button while a reverse renders.
class ReverseProgressBanner extends StatelessWidget {
  const ReverseProgressBanner({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<double?>(
      signal: controller.reverseProgress,
      builder: (context, progress, _) {
        if (progress == null) return const SizedBox.shrink();
        return Material(
          color: Palette.surfaceHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                const Icon(Icons.history, size: 18),
                const SizedBox(width: 8),
                Text('Reversing… ${(progress * 100).round()}%'),
                const SizedBox(width: 12),
                Expanded(child: LinearProgressIndicator(value: progress)),
                TextButton(onPressed: controller.cancelReverse, child: const Text('Cancel')),
              ],
            ),
          ),
        );
      },
    );
  }
}
