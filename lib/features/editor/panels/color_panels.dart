import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Clip;
import 'package:flutter/widgets.dart' as widgets show Clip;
import 'package:just_colours/just_colours.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';

import '../../../app/services.dart';
import '../../../app/theme.dart';
import '../../../media/look_library.dart';
import '../color_editing.dart';
import '../editor_controller.dart';
import 'clip_panels.dart';

enum ColorTab {
  adjust('Adjust'),
  looks('Looks'),
  hsl('HSL'),
  curves('Curves'),
  wheels('Wheels');

  const ColorTab(this.label);

  final String label;
}

String _format(EffectParamSpec p, double v) {
  if (p.key == 'stops') return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}';
  return v.toStringAsFixed(p.max.abs() >= 10 ? 0 : 2);
}

/// A slider bound to one parameter of a typed (one-per-clip) effect.
class TypedSlider extends StatelessWidget {
  const TypedSlider({
    super.key,
    required this.controller,
    required this.clip,
    required this.spec,
    required this.paramKey,
    this.label,
  });

  final EditorController controller;
  final Clip clip;
  final EffectSpec spec;
  final String paramKey;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final p = spec.params.firstWhere((p) => p.key == paramKey);
    return ValueSlider(
      label: label ?? p.label,
      value: controller.typedParam(clip, spec, paramKey),
      min: p.min,
      max: p.max,
      defaultValue: p.defaultValue,
      controller: controller,
      format: (v) => _format(p, v),
      onChanged: (v) => controller.setTypedParam(spec, paramKey, v),
      keyframed: controller.typedKeyframed(clip, spec, paramKey),
      onKeyframe: () => controller.toggleTypedKeyframe(spec, paramKey),
    );
  }
}

/// Colour grading: tone sliders, LUT looks, HSL, curves and colour wheels.
class ColorPanel extends StatefulWidget {
  const ColorPanel({super.key, required this.controller, this.initialTab = ColorTab.adjust});

  final EditorController controller;
  final ColorTab initialTab;

  @override
  State<ColorPanel> createState() => _ColorPanelState();
}

class _ColorPanelState extends State<ColorPanel> {
  EditorController get c => widget.controller;

  late ColorTab _tab = widget.initialTab;
  int _band = 0;
  int _channel = 0;
  ui.Image? _sample;

  static const _bandColors = [
    Color(0xFFE53935),
    Color(0xFFFB8C00),
    Color(0xFFFDD835),
    Color(0xFF43A047),
    Color(0xFF00ACC1),
    Color(0xFF1E88E5),
    Color(0xFF8E24AA),
    Color(0xFFD81B60),
  ];
  static const _channelColors = [Colors.white, Color(0xFFFF5A5A), Color(0xFF4CD964), Color(0xFF4C8DFF)];
  static const _channelLabels = ['Master', 'Red', 'Green', 'Blue'];

  @override
  void initState() {
    super.initState();
    unawaited(
      sampleFrame().then((image) {
        if (mounted) setState(() => _sample = image);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, asset) {
        if (asset != null && !asset.kind.isVisual) {
          return const PanelSection(
            title: 'Colour',
            child: Text('Colour applies to visual clips.', style: TextStyle(color: Palette.textMuted)),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                children: [
                  for (final tab in ColorTab.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(tab.label),
                        selected: _tab == tab,
                        onSelected: (_) => setState(() => _tab = tab),
                      ),
                    ),
                ],
              ),
            ),
            switch (_tab) {
              ColorTab.adjust => _adjust(clip),
              ColorTab.looks => _looks(clip, asset),
              ColorTab.hsl => _hsl(clip),
              ColorTab.curves => _curves(clip),
              ColorTab.wheels => _wheels(clip),
            },
          ],
        );
      },
    );
  }

  Widget _reset(Clip clip, Iterable<String> types) {
    final set = types.toSet();
    final any = clip.effects.any((e) => set.contains(e.type));
    return TextButton(onPressed: any ? () => c.removeTypedEffects(set) : null, child: const Text('Reset'));
  }

  Widget _adjust(Clip clip) => PanelSection(
    title: 'Adjust',
    trailing: _reset(clip, EffectCatalog.adjustSliders.map((s) => s.type)),
    child: Column(
      children: [
        for (final spec in EffectCatalog.adjustSliders)
          TypedSlider(controller: c, clip: clip, spec: spec, paramKey: spec.params.first.key, label: spec.label),
      ],
    ),
  );

  // ---------------------------------------------------------------------------
  // Looks
  // ---------------------------------------------------------------------------

  /// The picture looks are previewed on: the clip's frame near the playhead.
  (ui.Image?, String) _previewSource(Clip clip, MediaAsset? asset) {
    if (asset != null && asset.kind.isVisual) {
      final t = asset.isStill
          ? 0
          : (clip.sourceTimeAt(c.playheadUs.value.clamp(clip.startUs, clip.endUs - 1)) ~/ usPerSecond * usPerSecond)
                .clamp(0, math.max(0, asset.durationUs - 1))
                .toInt();
      final image = c.thumbnails.peek(asset.uri, t, 160);
      if (image != null) return (image, '${asset.uri}|$t');
    }
    return (_sample, 'sample');
  }

  Widget _looks(Clip clip, MediaAsset? asset) {
    final library = service<LookLibrary>();
    final lut = c.typedEffect(clip, EffectCatalog.lut.type);
    return ListenableBuilder(
      listenable: Listenable.merge([library.previewsReady, library.changes, c.thumbnails.loaded]),
      builder: (context, _) {
        final (source, key) = _previewSource(clip, asset);
        return PanelSection(
          title: 'Looks',
          trailing: TextButton.icon(
            onPressed: () => _import(library),
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('Import .cube'),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 100,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _LookTile(name: 'None', image: source, selected: lut == null, onTap: () => c.setLook(null)),
                    for (final look in library.all)
                      _LookTile(
                        name: look.name,
                        image: source == null ? null : library.preview(look, source, key),
                        selected: lut?.resource == look.resource,
                        onTap: () => c.setLook(look.resource),
                        onLongPress: look.builtIn ? null : () => _removeLook(library, look),
                      ),
                  ],
                ),
              ),
              if (lut != null)
                TypedSlider(
                  controller: c,
                  clip: clip,
                  spec: EffectCatalog.lut,
                  paramKey: 'intensity',
                  label: 'Intensity',
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _import(LookLibrary library) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final look = await library.import();
      if (look != null) c.setLook(look.resource);
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Could not import: ${e is FormatException ? e.message : e}')));
    }
  }

  Future<void> _removeLook(LookLibrary library, Look look) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove "${look.name}"?'),
        content: const Text('Clips already using it keep their colour.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) library.remove(look);
  }

  // ---------------------------------------------------------------------------
  // HSL
  // ---------------------------------------------------------------------------

  Widget _hsl(Clip clip) {
    final band = EffectCatalog.hslBands[_band];
    return PanelSection(
      title: 'HSL',
      trailing: _reset(clip, [EffectCatalog.hsl.type]),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < _bandColors.length; i++)
                GestureDetector(
                  onTap: () => setState(() => _band = i),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: _bandColors[i],
                      shape: BoxShape.circle,
                      border: Border.all(color: i == _band ? Colors.white : Colors.transparent, width: 2.5),
                    ),
                    child: _bandChanged(clip, i)
                        ? const Center(child: Icon(Icons.circle, size: 6, color: Colors.white))
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TypedSlider(controller: c, clip: clip, spec: EffectCatalog.hsl, paramKey: '${band}H', label: 'Hue'),
          TypedSlider(controller: c, clip: clip, spec: EffectCatalog.hsl, paramKey: '${band}S', label: 'Saturation'),
          TypedSlider(controller: c, clip: clip, spec: EffectCatalog.hsl, paramKey: '${band}L', label: 'Luminance'),
        ],
      ),
    );
  }

  bool _bandChanged(Clip clip, int i) {
    final band = EffectCatalog.hslBands[i];
    return ['H', 'S', 'L'].any((k) => c.typedParam(clip, EffectCatalog.hsl, '$band$k') != 0);
  }

  // ---------------------------------------------------------------------------
  // Curves
  // ---------------------------------------------------------------------------

  Widget _curves(Clip clip) {
    final channel = EffectCatalog.curveChannels[_channel];
    final values = [
      for (var i = 0; i < EffectCatalog.curvePoints; i++) c.typedParam(clip, EffectCatalog.curves, '$channel$i'),
    ];
    final master = [
      for (var i = 0; i < EffectCatalog.curvePoints; i++) c.typedParam(clip, EffectCatalog.curves, 'master$i'),
    ];
    return PanelSection(
      title: 'Curves',
      trailing: _reset(clip, [EffectCatalog.curves.type]),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var i = 0; i < 4; i++)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: _channelColors[i], radius: 6),
                  label: Text(_channelLabels[i]),
                  selected: _channel == i,
                  onSelected: (_) => setState(() => _channel = i),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: AspectRatio(
                aspectRatio: 1,
                child: CurveEditor(
                  values: values,
                  ghost: _channel == 0 ? null : master,
                  color: _channelColors[_channel],
                  onChanged: (i, v) => c.setTypedParam(EffectCatalog.curves, '$channel$i', v),
                  onEnd: c.sealHistory,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Wheels
  // ---------------------------------------------------------------------------

  Widget _wheels(Clip clip) {
    final spec = EffectCatalog.wheels;
    return PanelSection(
      title: 'Colour wheels',
      trailing: _reset(clip, [spec.type]),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final wheel in EffectCatalog.wheelNames)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  children: [
                    Text(wheel[0].toUpperCase() + wheel.substring(1), style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 6),
                    AspectRatio(
                      aspectRatio: 1,
                      child: ColorWheel(
                        x: c.typedParam(clip, spec, '${wheel}X'),
                        y: c.typedParam(clip, spec, '${wheel}Y'),
                        onChanged: (x, y) => c.setTypedParams(spec, {'${wheel}X': x, '${wheel}Y': y}),
                        onEnd: c.sealHistory,
                      ),
                    ),
                    Slider(
                      value: c.typedParam(clip, spec, '${wheel}L').clamp(-1.0, 1.0),
                      min: -1,
                      max: 1,
                      onChanged: (v) => c.setTypedParam(spec, '${wheel}L', v),
                      onChangeEnd: (_) => c.sealHistory(),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LookTile extends StatelessWidget {
  const _LookTile({
    required this.name,
    required this.image,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final String name;
  final ui.Image? image;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: selected ? Palette.accent : Palette.outline, width: selected ? 2.5 : 1),
                  color: Palette.surfaceHigh,
                ),
                clipBehavior: widgets.Clip.antiAlias,
                child: image == null ? null : RawImage(image: image, fit: BoxFit.cover),
              ),
              const SizedBox(height: 4),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edits a curve with points at evenly spaced inputs by dragging them up/down.
class CurveEditor extends StatefulWidget {
  const CurveEditor({
    super.key,
    required this.values,
    required this.onChanged,
    this.onEnd,
    this.ghost,
    this.color = Colors.white,
  });

  final List<double> values;

  /// Another curve drawn faintly behind (the master curve).
  final List<double>? ghost;
  final void Function(int index, double value) onChanged;
  final VoidCallback? onEnd;
  final Color color;

  @override
  State<CurveEditor> createState() => _CurveEditorState();
}

/// Space around the plot so handles at the edges stay visible.
const double _curveInset = 12;

class _CurveEditorState extends State<CurveEditor> {
  int? _active;

  int _nearest(Offset p, Size size) {
    var best = 0;
    var bestD = double.infinity;
    final n = widget.values.length;
    final w = size.width - 2 * _curveInset;
    final h = size.height - 2 * _curveInset;
    for (var i = 0; i < n; i++) {
      final q = Offset(_curveInset + i / (n - 1) * w, _curveInset + (1 - widget.values[i]) * h);
      final d = (q - p).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _update(Offset p, Size size) {
    final i = _active;
    if (i == null) return;
    widget.onChanged(i, (1 - (p.dy - _curveInset) / (size.height - 2 * _curveInset)).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          onPanStart: (d) {
            setState(() => _active = _nearest(d.localPosition, size));
            _update(d.localPosition, size);
          },
          onPanUpdate: (d) => _update(d.localPosition, size),
          onPanEnd: (_) {
            setState(() => _active = null);
            widget.onEnd?.call();
          },
          onDoubleTapDown: (d) {
            final i = _nearest(d.localPosition, size);
            widget.onChanged(i, i / (widget.values.length - 1));
            widget.onEnd?.call();
          },
          onDoubleTap: () {},
          child: CustomPaint(size: size, painter: _CurvePainter(widget.values, widget.ghost, widget.color, _active)),
        );
      },
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.values, this.ghost, this.color, this.active);

  final List<double> values;
  final List<double>? ghost;
  final Color color;
  final int? active;

  Path _path(List<double> v, Size size) {
    final curve = MonotoneCurve(v);
    final path = Path();
    for (var i = 0; i <= 64; i++) {
      final x = i / 64;
      final p = Offset(x * size.width, (1 - curve.at(x)) * size.height);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size full) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & full, const Radius.circular(8)),
      Paint()..color = Palette.surfaceHigh,
    );
    canvas.translate(_curveInset, _curveInset);
    final size = Size(full.width - 2 * _curveInset, full.height - 2 * _curveInset);
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = Palette.background.withValues(alpha: 0.35));
    final grid = Paint()
      ..color = Palette.outline
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(size.width * i / 4, 0), Offset(size.width * i / 4, size.height), grid);
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), grid);
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      grid..color = Palette.outline.withValues(alpha: 0.8),
    );
    final g = ghost;
    if (g != null) {
      canvas.drawPath(
        _path(g, size),
        Paint()
          ..color = Colors.white24
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.drawPath(
      _path(values, size),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    for (var i = 0; i < values.length; i++) {
      final p = Offset(i / (values.length - 1) * size.width, (1 - values[i]) * size.height);
      canvas.drawCircle(p, i == active ? 9 : 7, Paint()..color = Colors.black);
      canvas.drawCircle(p, i == active ? 7 : 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.color != color || old.active != active || !_same(old.values, values) || !_same(old.ghost, ghost);

  static bool _same(List<double>? a, List<double>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A hue disc with a draggable puck; ([x], [y]) is the tint in the unit disc
/// on the same Cb/Cr plane the engine uses, so the colour under the puck is
/// the colour the wheel pushes towards.
class ColorWheel extends StatelessWidget {
  const ColorWheel({super.key, required this.x, required this.y, required this.onChanged, this.onEnd});

  final double x;
  final double y;
  final void Function(double x, double y) onChanged;
  final VoidCallback? onEnd;

  void _set(Offset p, Size size) {
    final r = size.shortestSide / 2;
    var dx = (p.dx - size.width / 2) / r;
    var dy = -(p.dy - size.height / 2) / r;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len > 1) {
      dx /= len;
      dy /= len;
    }
    onChanged(dx, dy);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return GestureDetector(
          onPanStart: (d) => _set(d.localPosition, size),
          onPanUpdate: (d) => _set(d.localPosition, size),
          onPanEnd: (_) => onEnd?.call(),
          onDoubleTap: () {
            onChanged(0, 0);
            onEnd?.call();
          },
          child: CustomPaint(size: size, painter: _WheelPainter(x, y)),
        );
      },
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.x, this.y);

  final double x;
  final double y;

  /// Display colour for direction [theta] (counter-clockwise from +Cb).
  static Color _hueAt(double theta) {
    final cb = math.cos(theta);
    final cr = math.sin(theta);
    final r = 0.5 + 1.5748 * cr * 0.45;
    final g = 0.5 - (0.1873 * cb + 0.4681 * cr) * 0.45;
    final b = 0.5 + 1.8556 * cb * 0.45;
    return Color.from(alpha: 1, red: r.clamp(0.0, 1.0), green: g.clamp(0.0, 1.0), blue: b.clamp(0.0, 1.0));
  }

  static final List<Color> _sweep = [for (var i = 0; i <= 36; i++) _hueAt(-i / 36 * 2 * math.pi)];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: center, radius: r);
    // SweepGradient runs clockwise on screen, which is our -theta.
    canvas.drawCircle(center, r, Paint()..shader = SweepGradient(colors: _sweep).createShader(rect));
    canvas.drawCircle(
      center,
      r,
      Paint()..shader = const RadialGradient(colors: [Color(0xFF808080), Color(0x00808080)]).createShader(rect),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.stroke,
    );
    final puck = center + Offset(x * r, -y * r);
    canvas.drawLine(center, puck, Paint()..color = Colors.white70);
    canvas.drawCircle(puck, 7, Paint()..color = Colors.black);
    canvas.drawCircle(puck, 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.x != x || old.y != y;
}

// -----------------------------------------------------------------------------
// Mask
// -----------------------------------------------------------------------------

IconData maskIcon(MaskShape? shape) => switch (shape) {
  null => Icons.block,
  MaskShape.linear => Icons.horizontal_rule,
  MaskShape.mirror => Icons.drag_handle,
  MaskShape.circle => Icons.circle_outlined,
  MaskShape.rectangle => Icons.crop_square,
  MaskShape.heart => Icons.favorite_border,
  MaskShape.star => Icons.star_border,
};

/// Picks and shapes the clip's mask; while open, the canvas edits the mask.
class MaskPanel extends StatefulWidget {
  const MaskPanel({super.key, required this.controller, this.editOnOpen = true});

  final EditorController controller;

  /// Whether opening the panel switches the canvas to mask editing (phone
  /// sheet); otherwise (desktop inspector) a switch toggles it.
  final bool editOnOpen;

  @override
  State<MaskPanel> createState() => _MaskPanelState();
}

class _MaskPanelState extends State<MaskPanel> {
  EditorController get c => widget.controller;

  // The canvas listens to this signal, so it changes after the frame rather
  // than while widgets are building or being torn down.
  @override
  void initState() {
    super.initState();
    if (widget.editOnOpen) scheduleMicrotask(() => c.maskEditing.value = true);
  }

  @override
  void dispose() {
    final controller = c;
    scheduleMicrotask(() => controller.maskEditing.value = false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, asset) {
        final mask = clip.mask;
        final local = c.localPlayhead(clip);
        final tolerance = c.keyframeTolerance;

        Widget slider(String key, String label, double min, double max, {double scale = 1, int digits = 2}) {
          final value = mask!.value(key);
          return ValueSlider(
            label: label,
            value: value.at(local) * scale,
            min: min,
            max: max,
            defaultValue: ClipMask.preset(mask.shape).value(key).value * scale,
            controller: c,
            format: (v) => v.toStringAsFixed(digits),
            onChanged: (v) => c.updateMask(
              (m, l) => m.withValue(key, m.value(key).withValueAt(l, v / scale)),
              coalesceKey: ('mask', clip.id, key),
            ),
            keyframed: value.keyframeNear(local, toleranceUs: tolerance) != null,
            onKeyframe: () => c.updateMask((m, l) {
              final v = m.value(key);
              return m.withValue(
                key,
                v.keyframeNear(l, toleranceUs: tolerance) != null
                    ? v.removeKeyframeNear(l, toleranceUs: tolerance)
                    : v.setKeyframe(l, v.at(l)),
              );
            }, coalesceKey: ('mask-kf', clip.id, key, local)),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelSection(
              title: 'Mask',
              trailing: mask == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Invert', style: TextStyle(fontSize: 13)),
                        Switch(
                          value: mask.invert,
                          onChanged: (v) => c.setMask(mask.copyWith(invert: v)),
                        ),
                      ],
                    ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final shape in <MaskShape?>[null, ...MaskShape.values])
                    ChoiceChip(
                      avatar: Icon(maskIcon(shape), size: 18),
                      label: Text(shape?.label ?? 'None'),
                      selected: mask?.shape == shape,
                      onSelected: (_) {
                        if (shape == null) {
                          c.setMask(null);
                        } else if (mask == null) {
                          c.setMask(ClipMask.preset(shape));
                        } else {
                          c.setMask(mask.copyWith(shape: shape));
                        }
                      },
                    ),
                ],
              ),
            ),
            if (mask != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    if (widget.editOnOpen)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 4),
                        child: Text(
                          'Drag on the preview to move the mask; pinch to resize and rotate it.',
                          style: TextStyle(fontSize: 12, color: Palette.textMuted),
                        ),
                      )
                    else
                      SignalBuilder<bool>(
                        signal: c.maskEditing,
                        builder: (context, editing, _) => Row(
                          children: [
                            const Expanded(child: Text('Edit mask on the canvas', style: TextStyle(fontSize: 13))),
                            Switch(value: editing, onChanged: (v) => c.maskEditing.value = v),
                          ],
                        ),
                      ),
                    slider('feather', 'Feather', 0, 1),
                    if (mask.shape == MaskShape.rectangle) slider('roundness', 'Roundness', 0, 1),
                    if (mask.shape.hasSize) slider('width', 'Width', 0.02, 2),
                    if (mask.shape.hasSize || mask.shape == MaskShape.mirror)
                      slider('height', mask.shape == MaskShape.mirror ? 'Band' : 'Height', 0.02, 2),
                    slider('rotation', 'Rotation', -180, 180, digits: 0),
                    slider('x', 'Position x', -1, 1),
                    slider('y', 'Position y', -1, 1),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Keys
// -----------------------------------------------------------------------------

/// Chroma key (green / blue screen) and luma key.
class KeyPanel extends StatelessWidget {
  const KeyPanel({super.key, required this.controller});

  final EditorController controller;

  static const _green = (0.0, 0.85, 0.25);
  static const _blue = (0.1, 0.3, 0.95);

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, asset) {
        final chroma = c.typedEffect(clip, EffectCatalog.chromaKey.type);
        final luma = c.typedEffect(clip, EffectCatalog.lumaKey.type);
        final local = c.localPlayhead(clip);
        final keyColor = chroma == null
            ? null
            : Color.from(
                alpha: 1,
                red: chroma.param('r', local).clamp(0.0, 1.0),
                green: chroma.param('g', local).clamp(0.0, 1.0),
                blue: chroma.param('b', local).clamp(0.0, 1.0),
              );
        void setKey((double, double, double) rgb) =>
            c.setTypedParams(EffectCatalog.chromaKey, {'r': rgb.$1, 'g': rgb.$2, 'b': rgb.$3});

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelSection(
              title: 'Chroma key',
              trailing: Switch(
                value: chroma != null,
                onChanged: (on) => c.toggleTypedEffect(EffectCatalog.chromaKey, on),
              ),
              child: chroma == null
                  ? const Text(
                      'Removes a green or blue screen.',
                      style: TextStyle(color: Palette.textMuted, fontSize: 13),
                    )
                  : Column(
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 84, child: Text('Key colour', style: TextStyle(fontSize: 13))),
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: keyColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                            const SizedBox(width: 12),
                            _ColorDot(color: const Color(0xFF00D940), onTap: () => setKey(_green)),
                            _ColorDot(color: const Color(0xFF1A4DF2), onTap: () => setKey(_blue)),
                            IconButton(
                              tooltip: 'Pick from the frame',
                              icon: const Icon(Icons.colorize),
                              onPressed: asset == null || !asset.kind.isVisual
                                  ? null
                                  : () async {
                                      final picked = await _EyedropperDialog.show(context, c, clip, asset);
                                      if (picked != null) setKey(picked);
                                    },
                            ),
                            IconButton(
                              tooltip: 'Custom colour',
                              icon: const Icon(Icons.palette_outlined),
                              onPressed: () async {
                                final picked = await ColourQuickPickerDialog.show(
                                  context,
                                  initialColor: keyColor!,
                                  title: 'Key colour',
                                );
                                if (picked != null) setKey((picked.r, picked.g, picked.b));
                              },
                            ),
                          ],
                        ),
                        TypedSlider(controller: c, clip: clip, spec: EffectCatalog.chromaKey, paramKey: 'similarity'),
                        TypedSlider(controller: c, clip: clip, spec: EffectCatalog.chromaKey, paramKey: 'smoothness'),
                        TypedSlider(controller: c, clip: clip, spec: EffectCatalog.chromaKey, paramKey: 'spill'),
                      ],
                    ),
            ),
            PanelSection(
              title: 'Luma key',
              trailing: Switch(value: luma != null, onChanged: (on) => c.toggleTypedEffect(EffectCatalog.lumaKey, on)),
              child: luma == null
                  ? const Text(
                      'Removes dark (or bright) areas.',
                      style: TextStyle(color: Palette.textMuted, fontSize: 13),
                    )
                  : Column(
                      children: [
                        TypedSlider(controller: c, clip: clip, spec: EffectCatalog.lumaKey, paramKey: 'threshold'),
                        TypedSlider(controller: c, clip: clip, spec: EffectCatalog.lumaKey, paramKey: 'smoothness'),
                        Row(
                          children: [
                            const Expanded(child: Text('Remove bright areas instead', style: TextStyle(fontSize: 13))),
                            Switch(
                              value: luma.param('invert', local) >= 0.5,
                              onChanged: (v) => c.setTypedParam(EffectCatalog.lumaKey, 'invert', v ? 1 : 0),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        margin: const EdgeInsets.only(right: 8),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Shows the clip's frame at the playhead; a tap returns that pixel's colour.
class _EyedropperDialog extends StatefulWidget {
  const _EyedropperDialog(this.image);

  final ui.Image image;

  static Future<(double, double, double)?> show(
    BuildContext context,
    EditorController c,
    Clip clip,
    MediaAsset asset,
  ) async {
    final t = asset.isStill ? 0 : clip.sourceTimeAt(c.playheadUs.value.clamp(clip.startUs, clip.endUs - 1));
    final image = await c.thumbnails.get(asset.uri, t, 720);
    if (image == null || !context.mounted) return null;
    return showDialog<(double, double, double)>(context: context, builder: (_) => _EyedropperDialog(image));
  }

  @override
  State<_EyedropperDialog> createState() => _EyedropperDialogState();
}

class _EyedropperDialogState extends State<_EyedropperDialog> {
  ByteData? _pixels;
  Offset? _point;
  Color? _color;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.image.toByteData(format: ui.ImageByteFormat.rawRgba).then((data) {
        if (mounted) setState(() => _pixels = data);
      }),
    );
  }

  Color? _sample(Offset p, Size box) {
    final data = _pixels;
    if (data == null) return null;
    final w = widget.image.width;
    final h = widget.image.height;
    final scale = math.min(box.width / w, box.height / h);
    final ox = (box.width - w * scale) / 2;
    final oy = (box.height - h * scale) / 2;
    final x = ((p.dx - ox) / scale).floor();
    final y = ((p.dy - oy) / scale).floor();
    if (x < 0 || y < 0 || x >= w || y >= h) return null;
    // Average a 3×3 neighbourhood to skip noise.
    var r = 0;
    var g = 0;
    var b = 0;
    var n = 0;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final xx = (x + dx).clamp(0, w - 1).toInt();
        final yy = (y + dy).clamp(0, h - 1).toInt();
        final o = (yy * w + xx) * 4;
        r += data.getUint8(o);
        g += data.getUint8(o + 1);
        b += data.getUint8(o + 2);
        n++;
      }
    }
    return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tap the colour to remove'),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 360,
        height: 360,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final box = constraints.biggest;
            return GestureDetector(
              onTapDown: (d) => setState(() {
                _point = d.localPosition;
                _color = _sample(d.localPosition, box);
              }),
              onPanUpdate: (d) => setState(() {
                _point = d.localPosition;
                _color = _sample(d.localPosition, box);
              }),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RawImage(image: widget.image, fit: BoxFit.contain),
                  ),
                  if (_point != null)
                    Positioned(
                      left: _point!.dx - 16,
                      top: _point!.dy - 16,
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: _color,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _color == null ? null : () => Navigator.pop(context, (_color!.r, _color!.g, _color!.b)),
          child: const Text('Use colour'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Blend
// -----------------------------------------------------------------------------

/// Opacity and blend mode of a layer.
class BlendPanel extends StatelessWidget {
  const BlendPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return SelectedClipBuilder(
      controller: c,
      builder: (context, clip, asset) {
        final local = c.localPlayhead(clip);
        final opacity = clip.transform.opacity;
        final tolerance = c.keyframeTolerance;
        return PanelSection(
          title: 'Blend',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueSlider(
                label: 'Opacity',
                value: opacity.at(local) * 100,
                min: 0,
                max: 100,
                defaultValue: 100,
                controller: c,
                format: (v) => '${v.round()}%',
                onChanged: (v) => c.updateTransform(
                  (t, l) => t.copyWith(opacity: t.opacity.withValueAt(l, v / 100)),
                  coalesceKey: ('opacity', clip.id),
                ),
                keyframed: opacity.keyframeNear(local, toleranceUs: tolerance) != null,
                onKeyframe: () => c.updateTransform((t, l) {
                  final v = t.opacity;
                  return t.copyWith(
                    opacity: v.keyframeNear(l, toleranceUs: tolerance) != null
                        ? v.removeKeyframeNear(l, toleranceUs: tolerance)
                        : v.setKeyframe(l, v.at(l)),
                  );
                }, coalesceKey: ('opacity-kf', clip.id, local)),
              ),
              if (clip.kind != ClipKind.adjustment) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final blend in LayerBlend.values)
                      ChoiceChip(
                        label: Text(blend.label),
                        selected: clip.blend == blend,
                        onSelected: (_) => c.setBlend(blend),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
