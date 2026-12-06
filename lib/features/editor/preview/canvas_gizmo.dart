import 'dart:math' as math;

import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../color_editing.dart';
import '../editor_controller.dart';

/// Where a visual clip sits on the canvas at one moment, in canvas pixels.
class ClipQuad {
  const ClipQuad(this.center, this.size, this.rotationDeg);

  final Offset center;
  final Size size;

  /// Clockwise.
  final double rotationDeg;

  bool contains(Offset p) {
    final r = -rotationDeg * math.pi / 180;
    final d = p - center;
    final x = d.dx * math.cos(r) - d.dy * math.sin(r);
    final y = d.dx * math.sin(r) + d.dy * math.cos(r);
    return x.abs() <= size.width / 2 && y.abs() <= size.height / 2;
  }

  /// Mirrors the engine: fit/fill/stretch of the (cropped) source, then the
  /// clip's own scale, offset and rotation.
  /// [natural] is the drawn image size for text and stickers; [projectWidth]
  /// converts natural pixels to canvas pixels.
  static ClipQuad? of(
    Clip clip,
    MediaAsset? asset,
    Size canvas,
    int timelineUs, {
    (int, int)? natural,
    int projectWidth = 1080,
  }) {
    if (asset != null && !asset.kind.isVisual) return null;
    // Adjustment layers always cover the canvas.
    if (clip.kind == ClipKind.adjustment) return ClipQuad(canvas.center(Offset.zero), canvas, 0);
    final local = clip.localTime(timelineUs);
    final t = clip.transform;
    double sw = canvas.width;
    double sh = canvas.height;
    if (natural != null) {
      sw = natural.$1.toDouble();
      sh = natural.$2.toDouble();
    } else if (clip.kind != ClipKind.solid && asset != null && asset.displayWidth > 0) {
      sw = asset.displayWidth * clip.crop.widthFactor;
      sh = asset.displayHeight * clip.crop.heightFactor;
    }
    late double w;
    late double h;
    if (t.fit == FitMode.none) {
      final k = canvas.width / projectWidth;
      w = sw * k;
      h = sh * k;
    } else if (clip.kind == ClipKind.solid || t.fit == FitMode.stretch) {
      w = canvas.width;
      h = canvas.height;
    } else {
      final fx = canvas.width / sw;
      final fy = canvas.height / sh;
      final f = t.fit == FitMode.fill ? math.max(fx, fy) : math.min(fx, fy);
      w = sw * f;
      h = sh * f;
    }
    final scale = t.scale.at(local);
    return ClipQuad(
      Offset(canvas.width / 2 * (1 + t.x.at(local)), canvas.height / 2 * (1 + t.y.at(local))),
      Size(w * scale, h * scale),
      t.rotation.at(local),
    );
  }
}

/// Where a clip's mask sits on the canvas: centre, half size and rotation
/// (clockwise degrees), all following the clip.
class MaskOutline {
  const MaskOutline(this.mask, this.center, this.half, this.rotationDeg, this.reach);

  final ClipMask mask;
  final Offset center;
  final Size half;
  final double rotationDeg;

  /// Length that spans the canvas (for linear and mirror lines).
  final double reach;

  static MaskOutline of(ClipQuad quad, ClipMask mask, int local, Size canvas) {
    final t = quad.rotationDeg * math.pi / 180;
    final mx = mask.x.at(local) * quad.size.width / 2;
    final my = mask.y.at(local) * quad.size.height / 2;
    return MaskOutline(
      mask,
      quad.center + Offset(mx * math.cos(t) - my * math.sin(t), mx * math.sin(t) + my * math.cos(t)),
      Size(mask.width.at(local) * quad.size.width / 2, mask.height.at(local) * quad.size.height / 2),
      quad.rotationDeg + mask.rotation.at(local),
      canvas.longestSide * 1.5,
    );
  }

  /// The shape's outline around the origin (before rotation).
  Path path() {
    final w = half.width;
    final h = half.height;
    switch (mask.shape) {
      case MaskShape.linear:
        return Path()
          ..moveTo(-reach, 0)
          ..lineTo(reach, 0);
      case MaskShape.mirror:
        return Path()
          ..moveTo(-reach, -h)
          ..lineTo(reach, -h)
          ..moveTo(-reach, h)
          ..lineTo(reach, h);
      case MaskShape.circle:
        return Path()..addOval(Rect.fromCenter(center: Offset.zero, width: 2 * w, height: 2 * h));
      case MaskShape.rectangle:
        final r = mask.roundness.value.clamp(0.0, 1.0) * math.min(w, h);
        return Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: 2 * w, height: 2 * h),
            Radius.circular(r),
          ),
        );
      case MaskShape.heart:
        // The engine's heart (tip at the origin, lobes of radius √2/4 centred
        // at (±¼, ¾), y up) mapped into the mask box exactly as its shader does.
        Offset toBox(double qx, double qy) => Offset(qx / 0.62 * w, (0.45 - qy) / 0.58 * h);
        const r = 0.35355;
        Offset lobe(double side, int i) {
          final a = (-45 + 180 * i / 24) * math.pi / 180;
          return toBox(side * (0.25 + r * math.cos(a)), 0.75 + r * math.sin(a));
        }

        final tip = toBox(0, 0);
        final path = Path()..moveTo(tip.dx, tip.dy);
        // Tip → right lobe → cleft, then cleft → left lobe → tip.
        for (var i = 0; i <= 24; i++) {
          final p = lobe(1, i);
          path.lineTo(p.dx, p.dy);
        }
        for (var i = 24; i >= 0; i--) {
          final p = lobe(-1, i);
          path.lineTo(p.dx, p.dy);
        }
        return path..close();
      case MaskShape.star:
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5;
          final k = i.isEven ? 1.0 : 0.45;
          final p = Offset(math.cos(a) * w * k, math.sin(a) * h * k);
          i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        return path..close();
    }
  }
}

/// Canvas interaction layer: tap selects the topmost clip under the finger
/// (or toggles playback on empty canvas); drag moves the selected clip;
/// pinch scales and rotates it.
class CanvasGizmo extends StatefulWidget {
  const CanvasGizmo({super.key, required this.controller});

  final EditorController controller;

  @override
  State<CanvasGizmo> createState() => _CanvasGizmoState();
}

class _CanvasGizmoState extends State<CanvasGizmo> {
  EditorController get c => widget.controller;

  Offset? _focalStart;
  double _x0 = 0;
  double _y0 = 0;
  double _scale0 = 1;
  double _rotation0 = 0;
  String? _clipId;
  bool _snapX = false;
  bool _snapY = false;

  // Mask gesture start values.
  bool _maskGesture = false;
  double _mw0 = 0;
  double _mh0 = 0;
  double _mr0 = 0;

  /// Topmost visible visual clip at the playhead whose quad contains [p].
  Clip? _hit(Offset p, Size canvas) {
    final project = c.current;
    final t = c.playheadUs.value;
    for (final track in project.videoTracks.toList().reversed) {
      if (track.hidden) continue;
      for (final clip in track.clips.reversed) {
        if (!clip.containsTime(t)) continue;
        final quad = _quad(clip, canvas, t);
        if (quad != null && quad.contains(p)) return clip;
      }
    }
    return null;
  }

  ClipQuad? _quad(Clip clip, Size canvas, int timeUs) {
    final project = c.current;
    final h = project.settings.height;
    final key = clip.text != null
        ? GraphicKeys.text(clip.text!, h)
        : clip.sticker != null
        ? GraphicKeys.sticker(clip.sticker!, h)
        : null;
    final drawn = key == null ? null : c.graphics.lookup(key);
    if (key != null && drawn == null) return null;
    return ClipQuad.of(
      clip,
      project.assetOf(clip),
      canvas,
      timeUs,
      natural: drawn == null ? null : (drawn.width, drawn.height),
      projectWidth: project.settings.width,
    );
  }

  Clip? _activeClip() {
    final clip = c.selectedClip;
    if (clip == null || !clip.containsTime(c.playheadUs.value)) return null;
    final asset = c.assetOf(clip);
    if (asset != null && !asset.kind.isVisual) return null;
    return clip;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final canvas = constraints.biggest;
        return SignalConsumer(
          signals: [c.project, c.selection, c.playheadUs, c.maskEditing],
          builder: (context, _) {
            final clip = _activeClip();
            final quad = clip == null ? null : _quad(clip, canvas, c.playheadUs.value);
            final mask = clip?.mask;
            final maskOutline = c.maskEditing.value && quad != null && mask != null
                ? MaskOutline.of(quad, mask, c.localPlayhead(clip!), canvas)
                : null;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) {
                final hit = _hit(d.localPosition, canvas);
                if (hit == null) {
                  c.togglePlay();
                } else {
                  c.select(hit.id);
                }
              },
              onScaleStart: (d) {
                final active = _activeClip();
                if (active == null) return;
                if (c.playing.value) c.pause();
                final local = c.localPlayhead(active);
                final activeMask = active.mask;
                _maskGesture = c.maskEditing.value && activeMask != null;
                if (_maskGesture) {
                  _clipId = active.id;
                  _focalStart = d.localFocalPoint;
                  _x0 = activeMask!.x.at(local);
                  _y0 = activeMask.y.at(local);
                  _mw0 = activeMask.width.at(local);
                  _mh0 = activeMask.height.at(local);
                  _mr0 = activeMask.rotation.at(local);
                  return;
                }
                final t = active.transform;
                _clipId = active.id;
                _focalStart = d.localFocalPoint;
                _x0 = t.x.at(local);
                _y0 = t.y.at(local);
                _scale0 = t.scale.at(local);
                _rotation0 = t.rotation.at(local);
              },
              onScaleUpdate: (d) {
                final start = _focalStart;
                final id = _clipId;
                if (start == null || id == null || c.selectedClip?.id != id) return;
                if (_maskGesture) {
                  final q = _quad(c.selectedClip!, canvas, c.playheadUs.value);
                  if (q == null) return;
                  // Finger movement in the clip's own (unrotated) frame.
                  final t = q.rotationDeg * math.pi / 180;
                  final dx = d.localFocalPoint.dx - start.dx;
                  final dy = d.localFocalPoint.dy - start.dy;
                  final lx = dx * math.cos(t) + dy * math.sin(t);
                  final ly = -dx * math.sin(t) + dy * math.cos(t);
                  final nx = (_x0 + lx / (q.size.width / 2)).clamp(-2.0, 2.0);
                  final ny = (_y0 + ly / (q.size.height / 2)).clamp(-2.0, 2.0);
                  final pinch = d.pointerCount > 1;
                  c.updateMask(
                    (m, l) => m.copyWith(
                      x: m.x.withValueAt(l, nx),
                      y: m.y.withValueAt(l, ny),
                      width: pinch ? m.width.withValueAt(l, (_mw0 * d.horizontalScale).clamp(0.02, 3.0)) : m.width,
                      height: pinch ? m.height.withValueAt(l, (_mh0 * d.verticalScale).clamp(0.02, 3.0)) : m.height,
                      rotation: pinch ? m.rotation.withValueAt(l, _mr0 + d.rotation * 180 / math.pi) : m.rotation,
                    ),
                    coalesceKey: ('mask-gizmo', id),
                  );
                  return;
                }
                var nx = _x0 + (d.localFocalPoint.dx - start.dx) / (canvas.width / 2);
                var ny = _y0 + (d.localFocalPoint.dy - start.dy) / (canvas.height / 2);
                final ns = (_scale0 * d.scale).clamp(0.05, 20.0);
                var nr = _rotation0 + d.rotation * 180 / math.pi;
                _snapX = nx.abs() < 0.02;
                _snapY = ny.abs() < 0.02;
                if (_snapX) nx = 0;
                if (_snapY) ny = 0;
                final nearest = (nr / 90).round() * 90.0;
                if ((nr - nearest).abs() < 3) nr = nearest;
                c.updateTransform(
                  (t, l) => t.copyWith(
                    x: t.x.withValueAt(l, nx),
                    y: t.y.withValueAt(l, ny),
                    scale: d.pointerCount > 1 ? t.scale.withValueAt(l, ns) : t.scale,
                    rotation: d.pointerCount > 1 ? t.rotation.withValueAt(l, nr) : t.rotation,
                  ),
                  coalesceKey: ('gizmo', id),
                );
                setState(() {});
              },
              onScaleEnd: (_) {
                _maskGesture = false;
                _focalStart = null;
                _clipId = null;
                _snapX = false;
                _snapY = false;
                c.sealHistory();
                setState(() {});
              },
              child: CustomPaint(
                size: canvas,
                painter: _GizmoPainter(
                  quad: quad,
                  mask: maskOutline,
                  guideX: _snapX && _focalStart != null,
                  guideY: _snapY && _focalStart != null,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _GizmoPainter extends CustomPainter {
  _GizmoPainter({required this.quad, required this.guideX, required this.guideY, this.mask});

  final ClipQuad? quad;
  final MaskOutline? mask;
  final bool guideX;
  final bool guideY;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = Palette.accent
      ..strokeWidth = 1;
    if (guideX) canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), guide);
    if (guideY) canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), guide);
    final q = quad;
    if (q == null) return;
    final m = mask;
    if (m != null) {
      canvas.save();
      canvas.translate(m.center.dx, m.center.dy);
      canvas.rotate(m.rotationDeg * math.pi / 180);
      final stroke = Paint()
        ..color = Palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawPath(m.path(), stroke);
      canvas.drawCircle(Offset.zero, 6, Paint()..color = Palette.accent);
      if (m.mask.shape == MaskShape.linear) {
        // Arrow towards the side that stays visible.
        final keep = m.mask.invert ? 1.0 : -1.0;
        canvas.drawLine(Offset.zero, Offset(0, 28 * keep), stroke);
        canvas.drawLine(Offset(0, 28 * keep), Offset(-6, 20 * keep), stroke);
        canvas.drawLine(Offset(0, 28 * keep), Offset(6, 20 * keep), stroke);
      }
      canvas.restore();
    }
    canvas.save();
    canvas.translate(q.center.dx, q.center.dy);
    canvas.rotate(q.rotationDeg * math.pi / 180);
    final rect = Rect.fromCenter(center: Offset.zero, width: q.size.width, height: q.size.height);
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    final handle = Paint()..color = Colors.white;
    for (final corner in [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight]) {
      canvas.drawCircle(corner, 5, handle);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GizmoPainter old) =>
      old.mask?.center != mask?.center ||
      old.mask?.half != mask?.half ||
      old.mask?.rotationDeg != mask?.rotationDeg ||
      old.mask?.mask != mask?.mask ||
      old.quad?.center != quad?.center ||
      old.quad?.size != quad?.size ||
      old.quad?.rotationDeg != quad?.rotationDeg ||
      old.guideX != guideX ||
      old.guideY != guideY;
}
