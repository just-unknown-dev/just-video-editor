import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_editor/media/thumbnail_cache.dart';
import 'package:just_video_editor/media/waveform_cache.dart';
import 'package:just_video_editor/media/waveform_store.dart';
import 'package:just_video_engine/just_video_engine.dart';

class _CountingEngine extends UnsupportedVideoEngine {
  final waveforms = <String>[];
  final thumbnails = <int>[];

  @override
  Future<Uint8List?> waveform(String uri, {int peaksPerSecond = 50}) async {
    waveforms.add(uri);
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<Uint8List?> thumbnail(String uri, int timeUs, {int maxSize = 160}) async {
    thumbnails.add(timeUs);
    return null;
  }
}

MediaAsset _asset({int sizeBytes = 1000}) => MediaAsset(
  id: 'a',
  uri: 'file:///clip.mp4',
  name: 'clip.mp4',
  kind: MediaKind.video,
  durationUs: 60 * usPerSecond,
  hasAudio: true,
  sizeBytes: sizeBytes,
);

void main() {
  group('waveforms', () {
    test('are decoded once, then read back from the store', () async {
      final engine = _CountingEngine();
      final store = MemoryWaveformStore();
      final first = WaveformCache(engine, Future.value(store));
      final results = await Future.wait([first.get(_asset()), first.get(_asset())]);
      expect(results, everyElement([1, 2, 3]), reason: 'callers while loading get the peaks too');
      expect(engine.waveforms, hasLength(1));

      // The next run (a new cache) reads the saved peaks.
      final next = WaveformCache(engine, Future.value(store));
      expect(await next.get(_asset()), [1, 2, 3]);
      expect(engine.waveforms, hasLength(1));

      // A changed file is decoded again.
      final changed = WaveformCache(engine, Future.value(store));
      await changed.get(_asset(sizeBytes: 2000));
      expect(engine.waveforms, hasLength(2));
    });

    test('still load when the store cannot be opened', () async {
      final engine = _CountingEngine();
      final cache = WaveformCache(engine, Future.error(StateError('no disk')));
      expect(await cache.get(_asset()), [1, 2, 3]);
    });
  });

  group('thumbnails', () {
    test('wait while paused and load newest first when resumed', () async {
      final engine = _CountingEngine();
      final cache = ThumbnailCache(engine, concurrency: 1)..paused = true;
      final loads = [for (var t = 0; t < 3; t++) cache.get('file:///clip.mp4', t, 160)];
      await pumpEventQueue();
      expect(engine.thumbnails, isEmpty);

      cache.paused = false;
      await Future.wait(loads);
      expect(engine.thumbnails, [2, 1, 0]);
    });

    test('drop the oldest requests beyond the queue limit', () async {
      final engine = _CountingEngine();
      final cache = ThumbnailCache(engine)..paused = true;
      final loads = [for (var t = 0; t < ThumbnailCache.maxQueued + 4; t++) cache.get('file:///clip.mp4', t, 160)];
      // The four oldest give up at once; the rest load when resumed.
      expect(await Future.wait(loads.take(4)), everyElement(isNull));
      expect(engine.thumbnails, isEmpty);
      cache.paused = false;
      await Future.wait(loads);
      expect(engine.thumbnails, hasLength(ThumbnailCache.maxQueued));
      expect(engine.thumbnails, isNot(contains(3)));
    });
  });
}
