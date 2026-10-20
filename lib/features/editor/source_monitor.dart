import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

/// Premiere's Source monitor: plays one media item on its own preview
/// session, with in and out marks for three-point edits into the timeline.
class SourceMonitor {
  SourceMonitor(this._engine, {required this.proxies});

  final VideoEngine _engine;

  /// Proxies to play instead of originals (source URI → proxy URI).
  final Map<String, String> Function() proxies;

  final Signal<MediaAsset?> asset = Signal(null);
  final Signal<int> positionUs = Signal(0);
  final Signal<bool> playing = Signal(false);
  final Signal<int?> inUs = Signal(null);
  final Signal<int?> outUs = Signal(null);
  final Signal<PreviewSession?> session = Signal(null);

  late final Ticker _ticker = Ticker((_) {
    final s = session.value;
    if (s != null) positionUs.value = s.estimatedPositionUs.clamp(0, durationUs);
  });
  Future<PreviewSession>? _creating;
  bool _disposed = false;

  int get durationUs {
    final a = asset.value;
    if (a == null) return 0;
    return a.isStill || a.durationUs <= 0 ? 3 * usPerSecond : a.durationUs;
  }

  /// The marked range, or the whole item.
  (int, int) get range {
    final start = inUs.value ?? 0;
    final end = outUs.value ?? durationUs;
    return end > start ? (start, end) : (0, durationUs);
  }

  Future<PreviewSession> _session() => _creating ??= () async {
    final s = await _engine.createPreview();
    if (_disposed) {
      await s.dispose();
      throw StateError('Source monitor closed');
    }
    s.state.addListener(_onState);
    session.value = s;
    return s;
  }();

  void _onState() {
    final s = session.value;
    if (s == null) return;
    final state = s.state.value;
    playing.value = state.isPlaying;
    if (state.isPlaying) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      positionUs.value = state.positionUs.clamp(0, durationUs);
    }
  }

  /// Loads [item] (marks cleared) and shows its first frame.
  Future<void> open(MediaAsset item) async {
    if (asset.value?.id == item.id) return;
    asset.value = item;
    inUs.value = null;
    outUs.value = null;
    positionUs.value = 0;
    final s = await _session();
    await s.pause();
    await s.setPlan(_planFor(item), positionUs: 0);
  }

  void close() {
    unawaited(session.value?.pause());
    asset.value = null;
    inUs.value = null;
    outUs.value = null;
  }

  /// A plan of just [item] at its own size.
  RenderPlan _planFor(MediaAsset item) {
    final w = item.displayWidth > 0 ? item.displayWidth : 1920;
    final h = item.displayHeight > 0 ? item.displayHeight : 1080;
    final empty = Project(
      id: 'source',
      name: item.name,
      createdAtMs: 0,
      modifiedAtMs: 0,
      settings: ProjectSettings(
        width: w.isEven ? w : w + 1,
        height: h.isEven ? h : h + 1,
        frameRate: item.frameRate > 0 ? FrameRate(item.frameRate.round()) : FrameRate.fps30,
      ),
    );
    final project = AddMedia([item], atUs: 0).apply(empty);
    return RenderPlan.compile(project, proxies: proxies());
  }

  Future<void> togglePlay() async {
    final s = session.value;
    if (s == null || asset.value == null) return;
    if (playing.value) {
      await s.pause();
    } else {
      if (positionUs.value >= durationUs - 1000) await s.seekTo(inUs.value ?? 0);
      await s.play();
    }
  }

  Future<void> pause() async => session.value?.pause();

  void seek(int timeUs) {
    final t = timeUs.clamp(0, durationUs);
    positionUs.value = t;
    unawaited(session.value?.seekTo(t));
  }

  void stepFrames(int frames) {
    final fps = (asset.value?.frameRate ?? 30) > 0 ? asset.value!.frameRate : 30.0;
    seek(positionUs.value + (frames * usPerSecond / fps).round());
  }

  void markIn() {
    inUs.value = positionUs.value;
    if ((outUs.value ?? durationUs) <= inUs.value!) outUs.value = null;
  }

  void markOut() {
    outUs.value = positionUs.value;
    if ((inUs.value ?? 0) >= outUs.value!) inUs.value = null;
  }

  void clearMarks() {
    inUs.value = null;
    outUs.value = null;
  }

  Future<void> dispose() async {
    _disposed = true;
    _ticker.dispose();
    final s = session.value;
    session.value = null;
    await s?.dispose();
  }
}
