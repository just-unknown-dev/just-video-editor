import 'dart:math' as math;

import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip, Easing;

import '../../../app/theme.dart';
import '../editor_controller.dart';

/// One animatable value of a clip.
class _Property {
  const _Property(this.id, this.label, this.min, this.max, this.read, this.write);

  final String id;
  final String label;
  final double min;
  final double max;
  final AnimatedValue Function(Clip clip) read;
  final Clip Function(Clip clip, AnimatedValue value) write;
}

List<_Property> _propertiesOf(Clip clip, MediaAsset? asset) {
  final visual = clip.kind != ClipKind.media || (asset?.kind.isVisual ?? false);
  final audible = asset?.hasAudio ?? false;
  _Property transform(
    String id,
    String label,
    double min,
    double max,
    AnimatedValue Function(ClipTransform) get,
    ClipTransform Function(ClipTransform, AnimatedValue) set,
  ) => _Property(id, label, min, max, (c) => get(c.transform), (c, v) => c.copyWith(transform: set(c.transform, v)));
  return [
    if (visual && clip.kind != ClipKind.adjustment) ...[
      transform('x', 'Position X', -2, 2, (t) => t.x, (t, v) => t.copyWith(x: v)),
      transform('y', 'Position Y', -2, 2, (t) => t.y, (t, v) => t.copyWith(y: v)),
      transform('scale', 'Scale', 0.05, 5, (t) => t.scale, (t, v) => t.copyWith(scale: v)),
      transform('rotation', 'Rotation', -360, 360, (t) => t.rotation, (t, v) => t.copyWith(rotation: v)),
    ],
    if (visual) transform('opacity', 'Opacity', 0, 1, (t) => t.opacity, (t, v) => t.copyWith(opacity: v)),
    if (audible) _Property('volume', 'Volume', 0, 2, (c) => c.volume, (c, v) => c.copyWith(volume: v)),
    for (final e in clip.effects)
      if (e.spec case final spec?)
        for (final p in spec.params)
          _Property(
            'fx:${e.id}:${p.key}',
            '${spec.label} · ${p.label}',
            p.min,
            p.max,
            (c) =>
                c.effects.firstWhere((x) => x.id == e.id, orElse: () => e).params[p.key] ??
                AnimatedValue(p.defaultValue),
            (c, v) => c.copyWith(
              effects: [
                for (final x in c.effects) x.id == e.id ? x.copyWith(params: {...x.params, p.key: v}) : x,
              ],
            ),
          ),
  ];
}

/// Graph editor for keyframes: pick a property, drag its keyframes in time
/// and value, choose the easing of each segment. Double-tap adds one.
class KeyframeGraphPanel extends StatefulWidget {
  const KeyframeGraphPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  State<KeyframeGraphPanel> createState() => _KeyframeGraphPanelState();
}

class _KeyframeGraphPanelState extends State<KeyframeGraphPanel> {
  String? _propertyId;
  int? _selected;

  EditorController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    return SignalConsumer(
      signals: [c.project, c.selection, c.panelTimeUs],
      builder: (context, _) {
        final clip = c.selectedClip;
        if (clip == null) return const SizedBox.shrink();
        final properties = _propertiesOf(clip, c.assetOf(clip));
        if (properties.isEmpty) return const SizedBox.shrink();
        final property = properties.firstWhere(
          (p) => p.id == _propertyId,
          orElse: () => properties.firstWhere((p) => p.read(clip).isAnimated, orElse: () => properties.first),
        );
        final value = property.read(clip);
        final selected = _selected != null && _selected! < value.keyframes.length ? _selected : null;
        final local = c.localPlayhead(clip);

        void commit(AnimatedValue v, {String label = 'Keyframes'}) =>
            c.updateSelected((cl) => property.write(cl, v), label: label, coalesceKey: ('graph', clip.id, property.id));

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Keyframes', style: TextStyle(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Previous keyframe',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _jump(clip, value, local, -1),
                    icon: const Icon(Icons.keyboard_arrow_left),
                  ),
                  IconButton(
                    tooltip: value.keyframeNear(local, toleranceUs: _tolerance) != null
                        ? 'Remove keyframe at playhead'
                        : 'Add keyframe at playhead',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final k = value.keyframeNear(local, toleranceUs: _tolerance);
                      commit(
                        k != null
                            ? value.removeKeyframeNear(local, toleranceUs: _tolerance)
                            : value.setKeyframe(local, value.at(local)),
                      );
                      c.sealHistory();
                    },
                    icon: Icon(
                      value.keyframeNear(local, toleranceUs: _tolerance) != null
                          ? Icons.diamond
                          : Icons.diamond_outlined,
                      color: Palette.accent,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next keyframe',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _jump(clip, value, local, 1),
                    icon: const Icon(Icons.keyboard_arrow_right),
                  ),
                ],
              ),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final p in properties)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: p.read(clip).isAnimated ? const Icon(Icons.diamond, size: 12) : null,
                          label: Text(p.label, style: const TextStyle(fontSize: 12)),
                          selected: p.id == property.id,
                          onSelected: (_) => setState(() {
                            _propertyId = p.id;
                            _selected = null;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _Graph(
                key: ValueKey((clip.id, property.id)),
                value: value,
                durationUs: clip.durationUs,
                min: property.min,
                max: property.max,
                playheadUs: local,
                selected: selected,
                onSelect: (i) => setState(() => _selected = i),
                onSeek: (t) => c.seek(clip.startUs + t),
                onChanged: commit,
                onDone: c.sealHistory,
              ),
              const SizedBox(height: 8),
              if (selected != null)
                _KeyframeBar(
                  keyframe: value.keyframes[selected],
                  isLast: selected == value.keyframes.length - 1,
                  onEasing: (easing) {
                    final frames = [...value.keyframes];
                    frames[selected] = frames[selected].copyWith(easing: easing);
                    commit(AnimatedValue(value.value, frames), label: 'Keyframe easing');
                    c.sealHistory();
                  },
                  onDelete: () {
                    final frames = [...value.keyframes]..removeAt(selected);
                    commit(
                      frames.isEmpty
                          ? AnimatedValue(value.keyframes[selected].value)
                          : AnimatedValue(value.value, frames),
                      label: 'Delete keyframe',
                    );
                    c.sealHistory();
                    setState(() => _selected = null);
                  },
                )
              else
                Text(
                  value.isAnimated
                      ? 'Tap a keyframe to change its easing · drag to move it · double-tap to add'
                      : 'Double-tap the graph or press ◇ to add the first keyframe',
                  style: TextStyle(color: Palette.textMuted, fontSize: 12),
                ),
            ],
          ),
        );
      },
    );
  }

  int get _tolerance => c.current.settings.frameRate.frameDurationUs ~/ 2;

  void _jump(Clip clip, AnimatedValue value, int local, int direction) {
    final times = [for (final k in value.keyframes) k.timeUs];
    final target = direction < 0
        ? times.lastWhere((t) => t < local - _tolerance, orElse: () => -1)
        : times.firstWhere((t) => t > local + _tolerance, orElse: () => -1);
    if (target >= 0) c.seek(clip.startUs + target);
  }
}

/// Easing and delete for the selected keyframe.
class _KeyframeBar extends StatelessWidget {
  const _KeyframeBar({required this.keyframe, required this.isLast, required this.onEasing, required this.onDelete});

  final Keyframe keyframe;
  final bool isLast;
  final ValueChanged<Easing> onEasing;
  final VoidCallback onDelete;

  static const _labels = {
    Easing.linear: 'Linear',
    Easing.easeIn: 'Ease in',
    Easing.easeOut: 'Ease out',
    Easing.easeInOut: 'Ease in-out',
    Easing.hold: 'Hold',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          '${formatClock(keyframe.timeUs, tenths: true)} · ${keyframe.value.toStringAsFixed(2)}',
          style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: isLast
              ? Text('Last keyframe: holds its value', style: TextStyle(color: Palette.textMuted, fontSize: 12))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final e in _labels.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(e.value, style: const TextStyle(fontSize: 11)),
                            selected: keyframe.easing == e.key,
                            onSelected: (_) => onEasing(e.key),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        IconButton(
          tooltip: 'Delete keyframe',
          visualDensity: VisualDensity.compact,
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline, size: 20),
        ),
      ],
    );
  }
}

class _Graph extends StatefulWidget {
  const _Graph({
    super.key,
    required this.value,
    required this.durationUs,
    required this.min,
    required this.max,
    required this.playheadUs,
    required this.selected,
    required this.onSelect,
    required this.onSeek,
    required this.onChanged,
    required this.onDone,
  });

  final AnimatedValue value;
  final int durationUs;
  final double min;
  final double max;
  final int playheadUs;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final ValueChanged<int> onSeek;
  final ValueChanged<AnimatedValue> onChanged;
  final VoidCallback onDone;

  @override
  State<_Graph> createState() => _GraphState();
}

class _GraphState extends State<_Graph> {
  static const _height = 170.0;
  static const _pad = EdgeInsets.fromLTRB(36, 10, 10, 18);

  /// Value range shown; frozen while dragging so the graph does not jump.
  (double, double)? _frozen;
  int? _dragging;

  (double, double) get _range {
    final frozen = _frozen;
    if (frozen != null) return frozen;
    final v = widget.value;
    var lo = v.value;
    var hi = v.value;
    for (final k in v.keyframes) {
      lo = math.min(lo, k.value);
      hi = math.max(hi, k.value);
    }
    final span = widget.max - widget.min;
    final margin = math.max((hi - lo) * 0.2, span * 0.05);
    return (math.max(widget.min, lo - margin), math.min(widget.max, hi + margin));
  }

  Rect _plot(Size size) => Rect.fromLTRB(_pad.left, _pad.top, size.width - _pad.right, size.height - _pad.bottom);

  double _x(Rect r, int t) => r.left + r.width * (widget.durationUs <= 0 ? 0 : t / widget.durationUs);
  double _y(Rect r, double v) {
    final (lo, hi) = _range;
    return r.bottom - r.height * ((v - lo) / (hi - lo == 0 ? 1 : hi - lo));
  }

  int _timeAt(Rect r, double x) => ((x - r.left) / r.width * widget.durationUs).round().clamp(0, widget.durationUs);
  double _valueAt(Rect r, double y) {
    final (lo, hi) = _range;
    return (lo + (r.bottom - y) / r.height * (hi - lo)).clamp(widget.min, widget.max).toDouble();
  }

  int? _hit(Rect r, Offset p) {
    final frames = widget.value.keyframes;
    int? best;
    var bestD = 18.0;
    for (var i = 0; i < frames.length; i++) {
      final d = (Offset(_x(r, frames[i].timeUs), _y(r, frames[i].value)) - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _move(Rect r, int index, Offset p) {
    final frames = [...widget.value.keyframes];
    final lo = index == 0 ? 0 : frames[index - 1].timeUs + 1000;
    final hi = index == frames.length - 1 ? widget.durationUs : frames[index + 1].timeUs - 1000;
    frames[index] = frames[index].copyWith(
      timeUs: _timeAt(r, p.dx).clamp(lo, math.max(lo, hi)),
      value: _valueAt(r, p.dy),
    );
    widget.onChanged(AnimatedValue(widget.value.value, frames));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, _height);
        final r = _plot(size);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final hit = _hit(r, d.localPosition);
            widget.onSelect(hit);
            if (hit == null) widget.onSeek(_timeAt(r, d.localPosition.dx));
          },
          onDoubleTapDown: (d) {
            final t = _timeAt(r, d.localPosition.dx);
            final next = widget.value.setKeyframe(t, _valueAt(r, d.localPosition.dy));
            widget.onChanged(next);
            widget.onDone();
            widget.onSelect(next.keyframes.indexWhere((k) => k.timeUs == t));
          },
          onPanStart: (d) {
            final hit = _hit(r, d.localPosition);
            if (hit == null) {
              widget.onSeek(_timeAt(r, d.localPosition.dx));
              return;
            }
            setState(() {
              _frozen = _range;
              _dragging = hit;
            });
            widget.onSelect(hit);
          },
          onPanUpdate: (d) {
            final index = _dragging;
            if (index == null) {
              widget.onSeek(_timeAt(r, d.localPosition.dx));
            } else {
              _move(r, index, d.localPosition);
            }
          },
          onPanEnd: (_) {
            if (_dragging != null) widget.onDone();
            setState(() {
              _frozen = null;
              _dragging = null;
            });
          },
          child: CustomPaint(
            size: size,
            painter: _GraphPainter(
              value: widget.value,
              plot: r,
              range: _range,
              durationUs: widget.durationUs,
              playheadUs: widget.playheadUs,
              selected: widget.selected,
              x: (t) => _x(r, t),
              y: (v) => _y(r, v),
            ),
          ),
        );
      },
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.value,
    required this.plot,
    required this.range,
    required this.durationUs,
    required this.playheadUs,
    required this.selected,
    required this.x,
    required this.y,
  });

  final AnimatedValue value;
  final Rect plot;
  final (double, double) range;
  final int durationUs;
  final int playheadUs;
  final int? selected;
  final double Function(int t) x;
  final double Function(double v) y;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = Palette.surfaceHigh;
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)), bg);

    final grid = Paint()
      ..color = Palette.outline
      ..strokeWidth = 1;
    final (lo, hi) = range;
    for (var i = 0; i <= 4; i++) {
      final v = lo + (hi - lo) * i / 4;
      final yy = y(v);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), grid);
      _text(canvas, _short(v), Offset(4, yy - 6), 9);
    }
    for (var i = 0; i <= 4; i++) {
      final t = durationUs * i ~/ 4;
      final xx = x(t);
      canvas.drawLine(Offset(xx, plot.top), Offset(xx, plot.bottom), grid);
      _text(canvas, formatClock(t, tenths: true), Offset(xx - 14, plot.bottom + 3), 9);
    }

    // The curve, sampled every 2 px.
    final curve = Path();
    final steps = math.max(2, (plot.width / 2).round());
    for (var i = 0; i <= steps; i++) {
      final t = durationUs * i ~/ steps;
      final p = Offset(x(t), y(value.at(t)));
      if (i == 0) {
        curve.moveTo(p.dx, p.dy);
      } else {
        curve.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(
      curve,
      Paint()
        ..color = Palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final head = x(playheadUs.clamp(0, durationUs));
    canvas.drawLine(
      Offset(head, plot.top - 6),
      Offset(head, plot.bottom),
      Paint()
        ..color = Palette.text
        ..strokeWidth = 1.5,
    );

    for (var i = 0; i < value.keyframes.length; i++) {
      final k = value.keyframes[i];
      final c = Offset(x(k.timeUs), y(k.value));
      final s = i == selected ? 8.0 : 6.0;
      final diamond = Path()
        ..moveTo(c.dx, c.dy - s)
        ..lineTo(c.dx + s, c.dy)
        ..lineTo(c.dx, c.dy + s)
        ..lineTo(c.dx - s, c.dy)
        ..close();
      canvas.drawPath(diamond, Paint()..color = i == selected ? Palette.text : Palette.accent);
      canvas.drawPath(
        diamond,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  static String _short(double v) => v.abs() >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  static void _text(Canvas canvas, String text, Offset at, double size) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: Palette.textMuted, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_GraphPainter old) =>
      old.value != value ||
      old.range != range ||
      old.playheadUs != playheadUs ||
      old.selected != selected ||
      old.durationUs != durationUs ||
      old.plot != plot;
}
