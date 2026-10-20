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

  static Future<(int, int)> pngSize(Uint8List png) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(png);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final size = (descriptor.width, descriptor.height);
    descriptor.dispose();
    buffer.dispose();
    return size;
  }
}
