import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'waveform_store.dart';

/// Audio peak data per media file: read from the [WaveformStore] when saved
/// before, otherwise decoded by the engine (once) and saved.
class WaveformCache {
  WaveformCache(this._engine, [Future<WaveformStore>? store])
    : _store = store ?? Future<WaveformStore>.value(MemoryWaveformStore());

  static const peaksPerSecond = 50;

  final VideoEngine _engine;
  final Future<WaveformStore> _store;
  final Map<String, Uint8List?> _peaks = {};
  final Map<String, Future<Uint8List?>> _loads = {};

  /// Notifies when any waveform finishes loading.
  final ValueNotifier<int> loaded = ValueNotifier(0);

  /// Saved peaks belong to one version of a file: its place, size and length.
  static String keyOf(MediaAsset asset) => '${asset.uri}|${asset.sizeBytes}|${asset.durationUs}|$peaksPerSecond';

  /// Peaks if ready; otherwise starts loading and returns null.
  Uint8List? peek(MediaAsset asset) {
    if (_peaks.containsKey(asset.uri)) return _peaks[asset.uri];
    unawaited(get(asset));
    return null;
  }

  Future<Uint8List?> get(MediaAsset asset) {
    final uri = asset.uri;
    if (_peaks.containsKey(uri)) return Future.value(_peaks[uri]);
    return _loads[uri] ??= _load(asset).whenComplete(() {
      _loads.remove(uri);
    });
  }

  Future<Uint8List?> _load(MediaAsset asset) async {
    final key = keyOf(asset);
    WaveformStore? store;
    Uint8List? data;
    try {
      store = await _store;
      data = await store.read(key);
    } catch (_) {
      // No saved peaks: decode them.
    }
    if (data == null) {
      try {
        data = await _engine.waveform(asset.uri, peaksPerSecond: peaksPerSecond);
      } catch (_) {
        data = null;
      }
      if (data != null) {
        try {
          await store?.write(key, data);
        } catch (_) {
          // Kept in memory for this run.
        }
      }
    }
    _peaks[asset.uri] = data;
    loaded.value++;
    return data;
  }
}
