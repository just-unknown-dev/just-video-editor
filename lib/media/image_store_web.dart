import 'dart:convert';
import 'dart:typed_data';

import 'image_store.dart';

Future<ImageStore> openImageStore() async => _MemoryImageStore();

/// The web engine reads images from `data:` URIs, so nothing touches disk.
class _MemoryImageStore implements ImageStore {
  final Map<String, RenderedImage> _images = {};

  @override
  Future<RenderedImage?> lookup(String key) async => _images[key];

  @override
  Future<RenderedImage?> save(String key, Uint8List png) async {
    final (w, h) = await ImageStore.pngSize(png);
    final image = RenderedImage(uri: 'data:image/png;base64,${base64Encode(png)}', width: w, height: h);
    _images[key] = image;
    return image;
  }
}
