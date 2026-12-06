import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../media/thumbnail_cache.dart';

/// Picks tick spacing so labels sit at least ~90px apart.
({double major, int minorDivisions}) rulerSpacing(double pps, FrameRate rate) {
  const steps = <double>[1 / 30, 1 / 15, 0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600];
  for (final s in steps) {
    if (s * pps >= 90) {
      final divisions = s < 1
          ? 2
          : (s == 2 || s == 10 || s == 120)
          ? 4
          : 5;
      return (major: s, minorDivisions: divisions);
    }
  }
  return (major: 3600, minorDivisions: 4);
}

String rulerLabel(double seconds, double major) {
  if (major < 1) {
    final whole = seconds.floor();
    final frac = seconds - whole;
    if (frac.abs() < 1e-6) return formatClock((seconds * usPerSecond).round());
    return '${(frac * 30).round()}f';
  }
  return formatClock((seconds * usPerSecond).round());
}

class RulerPainter extends CustomPainter {
  RulerPainter({
    required this.pps,
    required this.leadPad,
    required this.scrollX,
    required this.frameRate,
    required this.markers,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final double pps;
  final double leadPad;
  final double Function() scrollX;
  final FrameRate frameRate;
  final List<Marker> markers;

  Paint get _tick => Paint()
    ..color = Palette.outlineStrong
    ..strokeWidth = 1;
  Paint get _majorTick => Paint()
    ..color = Palette.textFaint
    ..strokeWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    final scroll = scrollX();
    final spacing = rulerSpacing(pps, frameRate);
    final major = spacing.major;
    final minor = major / spacing.minorDivisions;
    final startSec = math.max(0.0, (scroll - leadPad) / pps);
    final endSec = (scroll - leadPad + size.width) / pps;
    var t = (startSec / minor).floor() * minor;
    final style = TextStyle(fontSize: 10, color: Palette.textMuted, fontFeatures: [ui.FontFeature.tabularFigures()]);
    while (t <= endSec + minor) {
      final x = leadPad + t * pps - scroll;
      final isMajor = ((t / major) - (t / major).round()).abs() < 1e-6;
      if (isMajor) {
        canvas.drawLine(Offset(x, size.height - 10), Offset(x, size.height), _majorTick);
        final tp = TextPainter(
          text: TextSpan(text: rulerLabel(t, major), style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, size.height - 22));
      } else {
        canvas.drawLine(Offset(x, size.height - 5), Offset(x, size.height), _tick);
      }
      t += minor;
    }
    for (final m in markers) {
      final x = leadPad + m.timeUs / usPerSecond * pps - scroll;
      if (x < -10 || x > size.width + 10) continue;
      final path = Path()
        ..moveTo(x - 5, 2)
        ..lineTo(x + 5, 2)
        ..lineTo(x + 5, 9)
        ..lineTo(x, 14)
        ..lineTo(x - 5, 9)
        ..close();
      canvas.drawPath(path, Paint()..color = Color(m.color));
    }
  }

  @override
  bool shouldRepaint(RulerPainter old) =>
      old.pps != pps || old.leadPad != leadPad || old.markers != markers || old.frameRate != frameRate;
}

/// Frame thumbnails across a visual clip, painted only where visible.
class ThumbStripPainter extends CustomPainter {
  ThumbStripPainter({
    required this.clip,
    required this.asset,
    required this.pps,
    required this.cache,
    required this.visibleRange,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Clip clip;
  final MediaAsset asset;
  final double pps;
  final ThumbnailCache cache;

  /// Visible horizontal span in this clip's local pixels.
  final (double, double) Function() visibleRange;

  static const _nice = [250000, 500000, 1000000, 2000000, 5000000, 10000000, 30000000, 60000000];
  Paint get _placeholder => Paint()..color = Palette.videoClip;
  static final _divider = Paint()..color = const Color(0x55000000);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final tile = size.height;
    final (left, right) = visibleRange();
    final first = math.max(0, (left / tile).floor());
    final last = math.min((size.width / tile).ceil(), (right / tile).ceil() + 1);
    if (last <= first) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final tileSourceUs = tile / pps * usPerSecond * clip.speed;
    final quantum = _nice.firstWhere((q) => q >= tileSourceUs, orElse: () => _nice.last);
    for (var i = first; i < last; i++) {
      final rect = Rect.fromLTWH(i * tile, 0, tile, size.height);
      var timeUs = 0;
      if (!asset.isStill) {
        final offsetUs = ((i * tile + tile / 2) / pps * usPerSecond * clip.speed).round();
        final raw = clip.sourceStartUs + offsetUs;
        timeUs = ((raw / quantum).round() * quantum).clamp(0, math.max(0, asset.durationUs - 1));
      }
      final image = cache.peek(asset.uri, timeUs, 160);
      if (image == null) {
        canvas.drawRect(rect.deflate(0.5), _placeholder);
        continue;
      }
      final iw = image.width.toDouble();
      final ih = image.height.toDouble();
      final scale = math.max(rect.width / iw, rect.height / ih);
      final sw = rect.width / scale;
      final sh = rect.height / scale;
      final src = Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh);
      canvas.drawImageRect(image, src, rect, Paint()..filterQuality = FilterQuality.low);
      canvas.drawRect(Rect.fromLTWH(rect.right - 0.5, 0, 0.5, size.height), _divider);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ThumbStripPainter old) => old.clip != clip || old.pps != pps || old.asset != asset;
}

/// Diamonds at every keyframe time of a clip (any animated property).
class KeyframeMarksPainter extends CustomPainter {
  KeyframeMarksPainter({required this.clip, required this.pps});

  final Clip clip;
  final double pps;

  static Set<int> keyframeTimes(Clip clip) {
    final times = <int>{};
    void add(AnimatedValue v) {
      for (final k in v.keyframes) {
        times.add(k.timeUs);
      }
    }

    add(clip.volume);
    final t = clip.transform;
    for (final v in [t.x, t.y, t.scale, t.rotation, t.opacity]) {
      add(v);
    }
    for (final e in clip.effects) {
      e.params.values.forEach(add);
    }
    return times;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = Palette.accent;
    final stroke = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final y = size.height - 8;
    for (final t in keyframeTimes(clip)) {
      final x = t / usPerSecond * pps;
      if (x < -6 || x > size.width + 6) continue;
      final path = Path()
        ..moveTo(x, y - 5)
        ..lineTo(x + 5, y)
        ..lineTo(x, y + 5)
        ..lineTo(x - 5, y)
        ..close();
      canvas
        ..drawPath(path, fill)
        ..drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(KeyframeMarksPainter old) => old.clip != clip || old.pps != pps;
}

/// The clip's real audio waveform (peaks per source time), with its volume
/// curve applied so ducking and keyframes are visible. Painted only where
/// visible: a long clip is far wider than the screen.
class WaveformPainter extends CustomPainter {
  WaveformPainter({
    required this.clip,
    required this.peaks,
    required this.pps,
    required this.muted,
    required this.visibleRange,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Clip clip;

  /// Looked up on every paint: the data usually arrives after the first one.
  final Uint8List? Function() peaks;
  final double pps;
  final bool muted;

  /// Visible horizontal span in this clip's local pixels.
  final (double, double) Function() visibleRange;

  @override
  void paint(Canvas canvas, Size size) {
    final data = peaks();
    final paint = Paint()..color = (muted ? Palette.textMuted : Palette.audioWave).withValues(alpha: 0.7);
    final mid = size.height / 2 + 4;
    if (data == null || data.isEmpty) {
      canvas.drawLine(Offset(0, mid), Offset(size.width, mid), paint..strokeWidth = 1);
      return;
    }
    const perSecond = 50;
    final (left, right) = visibleRange();
    final end = math.min(size.width, right + 2);
    // Bars every 2px from the clip's start, so they do not shift as it scrolls.
    for (var x = math.max(0.0, (left / 2).floor() * 2.0); x < end; x += 2) {
      final localUs = (x / pps * usPerSecond).round();
      final sourceUs = clip.sourceTimeAt(clip.startUs + localUs);
      final i = (sourceUs * perSecond / usPerSecond).floor().clamp(0, data.length - 1);
      final level = data[i] / 255.0 * clip.volume.at(localUs).clamp(0, 2);
      final h = math.max(1.0, level * (size.height / 2 - 6));
      canvas.drawRect(Rect.fromLTRB(x, mid - h, x + 1.4, mid + h), paint);
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.clip != clip || old.pps != pps || old.muted != muted || !identical(old.peaks(), peaks());
}
