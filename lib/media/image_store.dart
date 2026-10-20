import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'image_store_io.dart' if (dart.library.js_interop) 'image_store_web.dart' as impl;

/// A generated image on disk that engines can load by [uri].
class RenderedImage {
  const RenderedImage({required this.uri, required this.width, required this.height});

  final String uri;
  final int width;
  final int height;
}

/// Persists generated PNGs (text, stickers, waveform-free graphics) by key.
abstract class ImageStore {
  static Future<ImageStore> open() => impl.openImageStore();

  /// Previously saved image for [key], if any.
  Future<RenderedImage?> lookup(String key);

  Future<RenderedImage?> save(String key, Uint8List png);

  static String fileNameFor(String key) => '${sha1.convert(utf8.encode(key))}.png';

  /// Width and height of a PNG, from its header (the IHDR chunk right after
  /// the signature); other images are decoded. Works on every platform
  /// (`ImageDescriptor` sizes are not available on the web).
  static Future<(int, int)> pngSize(Uint8List png) async {
    if (png.length >= 24 && ascii.decode(png.sublist(12, 16), allowInvalid: true) == 'IHDR') {
      final header = ByteData.sublistView(png);
      return (header.getUint32(16), header.getUint32(20));
    }
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    final size = (image.width, image.height);
    image.dispose();
    codec.dispose();
    return size;
  }
}
