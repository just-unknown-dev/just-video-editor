import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:just_video_engine/just_video_engine.dart';

/// Decoded frame thumbnails, shared by every clip on screen.
///
/// Requests are de-duplicated, limited to a few at a time, and served
/// newest-first so whatever just scrolled into view loads before stale work.
/// While [paused] (during playback) none start, so decoding for thumbnails
/// does not compete with playback.
class ThumbnailCache {
  ThumbnailCache(this._engine, {this.capacity = 400, this.concurrency = 3});

  final VideoEngine _engine;
  final int capacity;
  final int concurrency;

  final LinkedHashMap<String, ui.Image> _images = LinkedHashMap();
  final Map<String, Completer<ui.Image?>> _pending = {};
  final List<_Request> _queue = [];
  final Set<String> _failed = {};
  int _running = 0;
  bool _paused = false;

  /// Requests waiting beyond this many are dropped, oldest first (they
  /// scrolled past long ago); they are asked for again when shown.
  static const maxQueued = 96;

  /// Notifies whenever any thumbnail finishes loading.
  final ValueNotifier<int> loaded = ValueNotifier(0);

  static String keyOf(String uri, int timeUs, int maxSize) => '$uri|$timeUs|$maxSize';

  /// Whether new loads wait (queued requests keep until resumed).
  bool get paused => _paused;
  set paused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (!value) _pump();
  }

  /// The image if already decoded; otherwise schedules a load and returns null.
  ui.Image? peek(String uri, int timeUs, int maxSize) {
    final key = keyOf(uri, timeUs, maxSize);
    final image = _images.remove(key);
    if (image != null) {
      _images[key] = image; // refresh LRU position
      return image;
    }
    if (!_failed.contains(key)) unawaited(get(uri, timeUs, maxSize));
    return null;
  }

  Future<ui.Image?> get(String uri, int timeUs, int maxSize) {
    final key = keyOf(uri, timeUs, maxSize);
    final cached = _images[key];
    if (cached != null) return Future.value(cached);
    final pending = _pending[key];
    if (pending != null) return pending.future;
    final completer = Completer<ui.Image?>();
    _pending[key] = completer;
    _queue.add(_Request(key, uri, timeUs, maxSize));
    while (_queue.length > maxQueued) {
      _pending.remove(_queue.removeAt(0).key)?.complete(null);
    }
    _pump();
    return completer.future;
  }

  void _pump() {
    while (!_paused && _running < concurrency && _queue.isNotEmpty) {
      final request = _queue.removeLast();
      _running++;
      unawaited(
        _load(request).whenComplete(() {
          _running--;
          _pump();
        }),
      );
    }
  }

  Future<void> _load(_Request r) async {
    ui.Image? image;
    try {
      final bytes = await _engine.thumbnail(r.uri, r.timeUs, maxSize: r.maxSize);
      if (bytes != null) {
        final codec = await ui.instantiateImageCodec(bytes);
        image = (await codec.getNextFrame()).image;
        codec.dispose();
      }
    } catch (_) {
      image = null;
    }
    if (image == null) {
      _failed.add(r.key);
    } else {
      _images[r.key] = image;
      while (_images.length > capacity) {
        _images.remove(_images.keys.first)?.dispose();
      }
      loaded.value++;
    }
    _pending.remove(r.key)?.complete(image);
  }

  void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _failed.clear();
  }
}

class _Request {
  _Request(this.key, this.uri, this.timeUs, this.maxSize);

  final String key;
  final String uri;
  final int timeUs;
  final int maxSize;
}
