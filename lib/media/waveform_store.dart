import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'waveform_store_io.dart' if (dart.library.js_interop) 'waveform_store_web.dart' as impl;

/// Saved audio peaks by key, so long recordings are not decoded again for
/// their waveforms each time a project opens.
abstract class WaveformStore {
  static Future<WaveformStore> open() => impl.openWaveformStore();

  Future<Uint8List?> read(String key);

  Future<void> write(String key, Uint8List peaks);

  static String fileNameFor(String key) => '${sha1.convert(utf8.encode(key))}.peaks';
}

/// Keeps peaks for this run only (the web, tests).
class MemoryWaveformStore implements WaveformStore {
  final Map<String, Uint8List> _peaks = {};

  @override
  Future<Uint8List?> read(String key) async => _peaks[key];

  @override
  Future<void> write(String key, Uint8List peaks) async => _peaks[key] = peaks;
}
