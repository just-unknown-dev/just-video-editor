import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'image_store.dart';

/// Draws text and sticker clips into PNG images the engines composite.
///
/// Images are drawn at the project's canvas resolution, keyed by content, and
/// cached on disk, so the same text looks identical in preview and export on
/// every platform.
class GraphicsRasterizer {
  GraphicsRasterizer(this._store);

  final ImageStore _store;
  final Map<String, RenderedGraphic> _cache = {};
  final Map<String, Future<RenderedImage?>> _pending = {};

  /// Drawn image for a [GraphicKeys] key, if ready (a [GraphicResolver]).
  RenderedGraphic? lookup(String key) => _cache[key];

  /// Renders everything [project] needs that is not cached yet.
  Future<void> ensure(Project project) async {
    final h = project.settings.height;
    final jobs = <Future<void>>[];
    for (final clip in project.allClips) {
      final text = clip.text;
      if (text != null) {
        jobs.add(_ensure(GraphicKeys.text(text, h), () => _drawText(text, h)));
        if (text.animationIn == TextAnimation.typewriter) {
          for (final n in GraphicKeys.typewriterSteps(text.text.runes.length)) {
            jobs.add(_ensure(GraphicKeys.text(text, h, characters: n), () => _drawText(text, h, characters: n)));
          }
        }
      }
      final sticker = clip.sticker;
      if (sticker != null) jobs.add(_ensure(GraphicKeys.sticker(sticker, h), () => _drawSticker(sticker, h)));
    }
    await Future.wait(jobs);
  }

  Future<void> _ensure(String key, Future<Uint8List> Function() draw) async {
    if (_cache.containsKey(key)) return;
    final existing = _pending[key];
    if (existing != null) {
      await existing;
      return;
    }
    final future = () async {
      final stored = await _store.lookup(key);
      if (stored != null) return stored;
      final bytes = await draw();
      return _store.save(key, bytes);
    }();
    _pending[key] = future;
    final image = await future;
    _pending.remove(key);
    if (image != null) _cache[key] = RenderedGraphic(uri: image.uri, width: image.width, height: image.height);
  }

  Future<Uint8List> _drawText(TextContent t, int canvasHeight, {int? characters}) async {
    final px = t.fontSize * canvasHeight;
    final full = t.text.isEmpty ? ' ' : t.text;
    final shown = characters == null ? full : String.fromCharCodes(full.runes.take(characters));
    final style = TextStyle(
      fontFamily: t.fontFamily,
      fontSize: px,
      height: t.lineHeight,
      letterSpacing: t.letterSpacing * px,
      fontWeight: t.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: t.italic ? FontStyle.italic : FontStyle.normal,
      color: Color(t.color),
      shadows: t.shadow
          ? [Shadow(color: const Color(0x99000000), blurRadius: px * 0.12, offset: Offset(0, px * 0.04))]
          : null,
    );
    final align = switch (t.align) {
      TextAlignment.left => TextAlign.left,
      TextAlignment.center => TextAlign.center,
      TextAlignment.right => TextAlign.right,
    };
    final maxWidth = canvasHeight * 0.9 * 0.75;
    // Lay out the full text so the image size (and position) stays the same
    // while the typewriter reveals it.
    final layout = TextPainter(
      text: TextSpan(text: full, style: style),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    final painter = TextPainter(
      text: TextSpan(text: shown, style: style),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: layout.width, maxWidth: layout.width);
    final pad = px * (t.hasBackground ? 0.35 : 0.2);
    final width = (layout.width + pad * 2).ceil();
    final height = (layout.height + pad * 2).ceil();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (t.hasBackground) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Radius.circular(px * 0.25)),
        Paint()..color = Color(t.backgroundColor),
      );
    }
    if (t.strokeWidth > 0) {
      final stroke = TextPainter(
        text: TextSpan(
          text: shown,
          style: style.copyWith(
            shadows: const [],
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = t.strokeWidth * px
              ..strokeJoin = StrokeJoin.round
              ..color = Color(t.strokeColor),
          ),
        ),
        textAlign: align,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: layout.width, maxWidth: layout.width);
      stroke.paint(canvas, Offset(pad, pad));
    }
    painter.paint(canvas, Offset(pad, pad));
    return _encode(recorder.endRecording(), width, height);
  }

  Future<Uint8List> _drawSticker(StickerContent s, int canvasHeight) async {
    final size = (canvasHeight * 0.22).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rect = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
    switch (s.kind) {
      case StickerKind.emoji:
        final painter = TextPainter(
          text: TextSpan(
            text: s.value,
            style: TextStyle(fontSize: size * 0.8, height: 1),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, Offset((size - painter.width) / 2, (size - painter.height) / 2));
      case StickerKind.shape:
        final paint = Paint()..color = Color(s.color);
        final r = rect.deflate(size * 0.06);
        switch (s.shape) {
          case StickerShape.circle:
            canvas.drawOval(r, paint);
          case StickerShape.square:
            canvas.drawRect(r, paint);
          case StickerShape.roundedSquare:
            canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(size * 0.18)), paint);
          case StickerShape.heart:
            canvas.drawPath(_heart(r), paint);
          case StickerShape.star:
            canvas.drawPath(_star(r), paint);
          case StickerShape.arrow:
            canvas.drawPath(_arrow(r), paint);
        }
    }
    return _encode(recorder.endRecording(), size, size);
  }

  Future<Uint8List> _encode(ui.Picture picture, int width, int height) async {
    final image = await picture.toImage(math.max(1, width), math.max(1, height));
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }

  static Path _heart(Rect r) {
    final w = r.width;
    final h = r.height;
    return Path()
      ..moveTo(r.left + w / 2, r.top + h * 0.95)
      ..cubicTo(
        r.left - w * 0.1,
        r.top + h * 0.55,
        r.left + w * 0.1,
        r.top - h * 0.05,
        r.left + w / 2,
        r.top + h * 0.28,
      )
      ..cubicTo(
        r.left + w * 0.9,
        r.top - h * 0.05,
        r.left + w * 1.1,
        r.top + h * 0.55,
        r.left + w / 2,
        r.top + h * 0.95,
      )
      ..close();
  }

  static Path _star(Rect r) {
    final c = r.center;
    final outer = r.width / 2;
    final inner = outer * 0.45;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? outer : inner;
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(a) * radius, math.sin(a) * radius);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  static Path _arrow(Rect r) {
    final w = r.width;
    final h = r.height;
    return Path()
      ..moveTo(r.left, r.top + h * 0.38)
      ..lineTo(r.left + w * 0.55, r.top + h * 0.38)
      ..lineTo(r.left + w * 0.55, r.top + h * 0.15)
      ..lineTo(r.right, r.top + h * 0.5)
      ..lineTo(r.left + w * 0.55, r.top + h * 0.85)
      ..lineTo(r.left + w * 0.55, r.top + h * 0.62)
      ..lineTo(r.left, r.top + h * 0.62)
      ..close();
  }
}
