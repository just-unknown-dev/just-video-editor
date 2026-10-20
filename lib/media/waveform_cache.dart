import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_video_engine/just_video_engine.dart';

/// Audio peak data per media URI, loaded lazily from the engine.
class WaveformCache {
  WaveformCache(this._engine);

  static const peaksPerSecond = 50;

  final VideoEngine _engine;
  final Map<String, Uint8List?> _peaks = {};
  final Set<String> _loading = {};

  /// Notifies when any waveform finishes loading.
  final ValueNotifier<int> loaded = ValueNotifier(0);

  /// Peaks if ready; otherwise starts loading and returns null.
  Uint8List? peek(String uri) {
    if (_peaks.containsKey(uri)) return _peaks[uri];
    unawaited(get(uri));
    return null;
  }

  Future<Uint8List?> get(String uri) async {
    if (_peaks.containsKey(uri)) return _peaks[uri];
    if (!_loading.add(uri)) return null;
    try {
      final data = await _engine.waveform(uri, peaksPerSecond: peaksPerSecond);
      _peaks[uri] = data;
      loaded.value++;
      return data;
    } catch (_) {
      _peaks[uri] = null;
      return null;
    } finally {
      _loading.remove(uri);
    }
  }
}
