import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../media/thumbnail_cache.dart';

/// A single frame of [uri] at [timeUs], cover-fitted into its box.
class ThumbnailImage extends StatefulWidget {
  const ThumbnailImage({super.key, required this.uri, this.timeUs = 0, this.maxSize = 320, this.placeholder});

  final String? uri;
  final int timeUs;
  final int maxSize;
  final Widget? placeholder;

  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();
}

class _ThumbnailImageState extends State<ThumbnailImage> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ThumbnailImage old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri || old.timeUs != widget.timeUs) _load();
  }

  Future<void> _load() async {
    final uri = widget.uri;
    if (uri == null) return;
    final image = await service<ThumbnailCache>().get(uri, widget.timeUs, widget.maxSize);
    if (mounted && widget.uri == uri) setState(() => _image = image);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return widget.placeholder ??
          ColoredBox(
            color: Palette.surfaceHigh,
            child: Center(child: Icon(Icons.movie_outlined, color: Palette.textMuted)),
          );
    }
    return RawImage(image: image, fit: BoxFit.cover);
  }
}
