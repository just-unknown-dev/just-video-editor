import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' as widgets show Clip;
import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/adaptive_panel.dart';
import '../editor_controller.dart';
import '../panels/edit_panels.dart';
import 'timeline_painters.dart';

/// move: drag a clip; trim*: drag an edge; slip: Alt+drag a clip body (change
/// which source frames it shows); roll: Alt+drag an end handle onto the next
/// clip (move the cut between them).
enum _GestureKind { move, trimStart, trimEnd, slip, roll }

/// A clip being moved or trimmed. The pending command is applied to a copy of
/// the project on every pointer move, so the timeline shows the exact result
/// (including ripple on the main track) before anything is committed.
class _ClipGesture {
  _ClipGesture({
    required this.kind,
    required this.clip,
    required this.track,
    required this.grabOffsetUs,
    required this.grabDy,
  });

  final _GestureKind kind;
  final Clip clip;
  final Track track;
  final int grabOffsetUs;
  final double grabDy;
  EditCommand? command;
  Project? preview;
  int? snappedTo;
  int ghostStartUs = 0;
  double pointerY = 0;
}

class _Row {
  const _Row(this.track, this.top, this.height);

  final Track track;
  final double top;
  final double height;

  double get bottom => top + height;
}

/// Multi-track timeline.
///
/// With [fixedPlayhead] (phones) the playhead stays centred and dragging the
/// timeline scrubs; otherwise (desktop) the playhead moves and the view scrolls
/// independently, with click-to-seek on the ruler.
class TimelineView extends StatefulWidget {
  const TimelineView({super.key, required this.controller, required this.fixedPlayhead, this.showTrackHeaders = false});

  final EditorController controller;
  final bool fixedPlayhead;
  final bool showTrackHeaders;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> with SingleTickerProviderStateMixin {
  static const rulerHeight = 28.0;
  static const newTrackZone = 22.0;
  static const rowGap = 6.0;
  static const handleWidth = 18.0;

  late final AnimationController _fling = AnimationController.unbounded(vsync: this)
    ..addListener(_onFlingTick)
    ..addStatusListener((s) {
      if (s != AnimationStatus.forward && widget.fixedPlayhead && _flingScrubbing) {
        _flingScrubbing = false;
        c.endScrub();
      }
    });
  final ValueNotifier<double> _scrollX = ValueNotifier(0);
  final ValueNotifier<double> _scrollY = ValueNotifier(0);
  final GlobalKey _rootKey = GlobalKey();

  double _width = 0;
  double _height = 0;
  _ClipGesture? _gesture;
  _ClipGesture? _armedMouse;
  Offset? _armedAt;
  bool _panScrubbing = false;
  bool _flingScrubbing = false;
  bool _rulerScrubbing = false;
  double _scaleStartPps = 60;
  int _focalTimeUs = 0;
  int _lastPointerCount = 0;
  List<_Row> _rowsCache = const [];

  EditorController get c => widget.controller;
  bool get fixed => widget.fixedPlayhead;
  double get pps => c.pixelsPerSecond.value;
  double get headerW => widget.showTrackHeaders ? 128 : 0;
  double get areaW => math.max(1, _width - headerW);
  double get areaH => math.max(1, _height - rulerHeight);
  double get leadPad => fixed ? areaW / 2 : 24;
  double get videoRowH => fixed ? 54 : 62;
  double get audioRowH => fixed ? 38 : 44;

  double scrollX() => fixed ? c.playheadUs.value / usPerSecond * pps : _scrollX.value;
  double contentX(int us) => leadPad + us / usPerSecond * pps;
  double viewX(int us) => contentX(us) - scrollX();
  int timeAtView(double x) => ((x + scrollX() - leadPad) / pps * usPerSecond).round();

  double get minPps {
    final seconds = math.max(1.0, c.durationUs / usPerSecond);
    return math.min(20.0, math.max(0.5, areaW * 0.7 / seconds));
  }

  double get maxPps => c.current.settings.frameRate.fps * 40;

  double maxScrollX() => math.max(0, contentX(c.durationUs) + (fixed ? 0 : 160) - (fixed ? leadPad : areaW));

  @override
  void initState() {
    super.initState();
    c.playheadUs.addListener(_followPlayhead);
  }

  @override
  void dispose() {
    c.playheadUs.removeListener(_followPlayhead);
    _fling.dispose();
    _scrollX.dispose();
    _scrollY.dispose();
    super.dispose();
  }

  /// Desktop mode: page the view when playback runs off screen.
  void _followPlayhead() {
    if (fixed || !c.playing.value || _gesture != null) return;
    final x = viewX(c.playheadUs.value);
    if (x > areaW - 32 || x < 0) {
      _scrollX.value = (contentX(c.playheadUs.value) - 48).clamp(0, maxScrollX());
    }
  }

  // ---------------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------------

  List<_Row> _rows(Project p) {
    final rows = <_Row>[];
    var y = newTrackZone;
    final videos = p.videoTracks.toList().reversed;
    for (final t in videos) {
      rows.add(_Row(t, y, videoRowH));
      y += videoRowH + rowGap;
    }
    if (p.audioTracks.isNotEmpty) y += 6;
    for (final t in p.audioTracks) {
      rows.add(_Row(t, y, audioRowH));
      y += audioRowH + rowGap;
    }
    return rows;
  }

  double _contentHeight(List<_Row> rows) => (rows.isEmpty ? newTrackZone : rows.last.bottom) + newTrackZone + 24;

  double _maxScrollY(List<_Row> rows) => math.max(0, _contentHeight(rows) - areaH);

  Offset _toLocal(Offset global) {
    final box = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.globalToLocal(global) ?? global;
  }

  // ---------------------------------------------------------------------------
  // Pan, pinch, wheel
  // ---------------------------------------------------------------------------

  void _onScaleStart(ScaleStartDetails d) {
    if (_gesture != null) return;
    _fling.stop();
    _scaleStartPps = pps;
    _lastPointerCount = d.pointerCount;
    final local = d.localFocalPoint;
    _focalTimeUs = timeAtView(local.dx - headerW);
    if (!fixed && local.dy < rulerHeight) {
      _rulerScrubbing = true;
      c.beginScrub();
      c.scrubTo(timeAtView(local.dx - headerW));
      return;
    }
    if (fixed) {
      _panScrubbing = true;
      c.beginScrub();
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_gesture != null) return;
    _lastPointerCount = d.pointerCount;
    if (_rulerScrubbing) {
      c.scrubTo(timeAtView(d.localFocalPoint.dx - headerW));
      return;
    }
    if (d.pointerCount >= 2) {
      final next = (_scaleStartPps * d.horizontalScale).clamp(minPps, maxPps);
      c.pixelsPerSecond.value = next;
      if (!fixed) {
        _scrollX.value = (leadPad + _focalTimeUs / usPerSecond * next - (d.localFocalPoint.dx - headerW)).clamp(
          0,
          maxScrollX(),
        );
      }
    }
    final dx = d.focalPointDelta.dx;
    if (dx != 0) {
      if (fixed) {
        c.scrubTo(c.playheadUs.value - (dx / pps * usPerSecond).round());
      } else {
        _scrollX.value = (_scrollX.value - dx).clamp(0, maxScrollX());
      }
    }
    final dy = d.focalPointDelta.dy;
    if (dy != 0) {
      _scrollY.value = (_scrollY.value - dy).clamp(0, _maxScrollY(_rowsCache));
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_gesture != null) return;
    if (_rulerScrubbing) {
      _rulerScrubbing = false;
      c.endScrub();
      return;
    }
    final vx = d.velocity.pixelsPerSecond.dx;
    if (_lastPointerCount <= 1 && vx.abs() > 120) {
      final start = scrollX();
      _flingScrubbing = _panScrubbing;
      _panScrubbing = false;
      _fling.value = start;
      _fling.animateWith(ClampingScrollSimulation(position: start, velocity: -vx));
      return;
    }
    if (_panScrubbing) {
      _panScrubbing = false;
      c.endScrub();
    }
  }

  void _onFlingTick() {
    final px = _fling.value.clamp(0.0, fixed ? contentX(c.durationUs) - leadPad : maxScrollX());
    if (fixed) {
      c.scrubTo((px / pps * usPerSecond).round());
      if (px <= 0 || px >= contentX(c.durationUs) - leadPad) _fling.stop();
    } else {
      _scrollX.value = px;
    }
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed) {
      final local = _toLocal(e.position);
      final focalTime = timeAtView(local.dx - headerW);
      final next = (pps * math.exp(-e.scrollDelta.dy * 0.0025)).clamp(minPps, maxPps);
      c.pixelsPerSecond.value = next;
      if (!fixed) {
        _scrollX.value = (leadPad + focalTime / usPerSecond * next - (local.dx - headerW)).clamp(0, maxScrollX());
      }
      return;
    }
    final horizontal = keys.isShiftPressed || e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs();
    final delta = horizontal ? (e.scrollDelta.dx != 0 ? e.scrollDelta.dx : e.scrollDelta.dy) : e.scrollDelta.dy;
    final maxY = _maxScrollY(_rowsCache);
    if (!horizontal && maxY > 0) {
      _scrollY.value = (_scrollY.value + delta).clamp(0, maxY);
    } else if (fixed) {
      c.seek(c.playheadUs.value + (delta / pps * usPerSecond).round());
    } else {
      _scrollX.value = (_scrollX.value + delta).clamp(0, maxScrollX());
    }
  }

  void _onTapUp(TapUpDetails d) {
    final local = d.localPosition;
    if (local.dy < rulerHeight || !fixed) {
      if (local.dx >= headerW && (!fixed)) c.seek(timeAtView(local.dx - headerW));
    }
    if (local.dy >= rulerHeight) c.select(null);
  }

  // ---------------------------------------------------------------------------
  // Clip move / trim
  // ---------------------------------------------------------------------------

  void _startGesture(_GestureKind kind, Clip clip, Track track, Offset global) {
    if (track.locked) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Track is locked')));
      return;
    }
    _fling.stop();
    if (HardwareKeyboard.instance.isAltPressed) {
      if (kind == _GestureKind.move) kind = _GestureKind.slip;
      if (kind == _GestureKind.trimEnd) kind = _GestureKind.roll;
    }
    final local = _toLocal(global);
    final row = _rowsCache.firstWhere((r) => r.track.id == track.id, orElse: () => _rowsCache.first);
    final pointerContentY = local.dy - rulerHeight + _scrollY.value;
    c.select(clip.id);
    HapticFeedback.selectionClick();
    setState(() {
      _gesture = _ClipGesture(
        kind: kind,
        clip: clip,
        track: track,
        grabOffsetUs: timeAtView(local.dx - headerW) - clip.startUs,
        grabDy: pointerContentY - row.top,
      )..ghostStartUs = clip.startUs;
    });
    _updateGesture(global);
  }

  void _updateGesture(Offset global) {
    final g = _gesture;
    if (g == null) return;
    final local = _toLocal(global);
    final project = c.current;
    final threshold = (10 / pps * usPerSecond).round();
    final snapping = c.settings.snapping.value;
    final targets = SnapTargets.of(project, excludeClipIds: {g.clip.id}, playheadUs: c.playheadUs.value);
    final pointerUs = timeAtView(local.dx - headerW);
    g.pointerY = local.dy - rulerHeight + _scrollY.value;

    switch (g.kind) {
      case _GestureKind.move:
        var start = math.max(0, pointerUs - g.grabOffsetUs);
        g.snappedTo = null;
        if (snapping) {
          final snapped = targets.snapSpan(start, g.clip.durationUs, threshold);
          start = math.max(0, snapped.startUs);
          g.snappedTo = snapped.snappedTo;
        }
        g.ghostStartUs = start;
        final targetTrack = _targetTrackFor(g, g.pointerY - g.grabDy + videoRowH / 2);
        g.command = MoveClip(g.clip.id, toTrackId: targetTrack, startUs: start);
      case _GestureKind.trimStart || _GestureKind.trimEnd:
        var edge = pointerUs;
        g.snappedTo = null;
        if (snapping) {
          final s = targets.snap(edge, threshold);
          if (s != null) {
            edge = s;
            g.snappedTo = s;
          }
        }
        g.command = TrimClip(g.clip.id, g.kind == _GestureKind.trimStart ? TrimEdge.start : TrimEdge.end, edge);
      case _GestureKind.slip:
        final deltaUs = pointerUs - (g.clip.startUs + g.grabOffsetUs);
        final sourceDelta = (deltaUs * g.clip.speed / g.clip.rampFactor).round();
        g.snappedTo = null;
        g.command = SlipClip(g.clip.id, g.clip.sourceStartUs - sourceDelta);
      case _GestureKind.roll:
        var cut = pointerUs;
        g.snappedTo = null;
        if (snapping) {
          final s = targets.snap(cut, threshold);
          if (s != null) {
            cut = s;
            g.snappedTo = s;
          }
        }
        g.command = RollEdit(g.clip.id, cut);
    }
    final preview = g.command!.apply(project);
    setState(() => g.preview = preview);
  }

  /// Track under content y, or null for "new track" (above the top video row
  /// or below the last audio row). Keeps clips on tracks of the same kind.
  String? _targetTrackFor(_ClipGesture g, double contentY) {
    final kind = g.track.kind;
    final rows = _rows(c.current);
    final sameKind = rows.where((r) => r.track.kind == kind).toList();
    if (sameKind.isEmpty) return null;
    if (kind == TrackKind.video && contentY < sameKind.first.top - 4) return null;
    if (kind == TrackKind.audio && contentY > sameKind.last.bottom + 8) return null;
    for (final r in sameKind) {
      if (contentY >= r.top - rowGap / 2 && contentY < r.bottom + rowGap / 2) return r.track.id;
    }
    return contentY < sameKind.first.top ? sameKind.first.track.id : sameKind.last.track.id;
  }

  void _endGesture() {
    final g = _gesture;
    if (g == null) return;
    setState(() => _gesture = null);
    final command = g.command;
    if (command != null && g.preview != null && !identical(g.preview, c.current)) {
      c.execute(command, select: {g.clip.id});
    }
  }

  void _cancelGesture() => setState(() => _gesture = null);

  void _onRootPointerMove(PointerMoveEvent e) {
    if (_armedMouse != null && _gesture == null) {
      if ((e.position - _armedAt!).distance > 4) {
        final armed = _armedMouse!;
        _armedMouse = null;
        _startGesture(armed.kind, armed.clip, armed.track, _armedAt!);
      }
      return;
    }
    if (_gesture != null && (e.kind == PointerDeviceKind.mouse || _gesture!.kind != _GestureKind.move)) {
      _updateGesture(e.position);
    }
  }

  void _onRootPointerUp(PointerUpEvent e) {
    _armedMouse = null;
    if (_gesture != null && (e.kind == PointerDeviceKind.mouse || _gesture!.kind != _GestureKind.move)) {
      _endGesture();
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        _height = constraints.maxHeight;
        return SignalConsumer(
          signals: [c.project, c.selection, c.pixelsPerSecond],
          builder: (context, _) => _buildTimeline(context),
        );
      },
    );
  }

  Widget _buildTimeline(BuildContext context) {
    final g = _gesture;
    final project = g?.preview ?? c.current;
    final rows = _rows(project);
    _rowsCache = rows;
    // What moves the content. With a fixed playhead the view follows it; on
    // desktop the playhead moves over still content, so during playback only
    // the overlay repaints, not every clip.
    final scroll = fixed
        ? Listenable.merge([c.playheadUs, _scrollX, _scrollY])
        : Listenable.merge([_scrollX, _scrollY]);
    final contentWidth = contentX(project.durationUs) + areaW + 200;
    final contentHeight = _contentHeight(rows);

    return Listener(
      key: _rootKey,
      onPointerSignal: _onPointerSignal,
      onPointerMove: _onRootPointerMove,
      onPointerUp: _onRootPointerUp,
      onPointerCancel: (_) {
        _armedMouse = null;
        if (_gesture != null) _cancelGesture();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _onScaleStart,
        onScaleUpdate: _onScaleUpdate,
        onScaleEnd: _onScaleEnd,
        onTapUp: _onTapUp,
        child: ColoredBox(
          color: Palette.timeline,
          child: Stack(
            clipBehavior: widgets.Clip.hardEdge,
            children: [
              Positioned(
                left: headerW,
                top: 0,
                right: 0,
                height: rulerHeight,
                child: CustomPaint(
                  painter: RulerPainter(
                    pps: pps,
                    leadPad: leadPad,
                    scrollX: scrollX,
                    frameRate: project.settings.frameRate,
                    markers: project.markers,
                    repaint: scroll,
                  ),
                ),
              ),
              Positioned(
                left: headerW,
                top: rulerHeight,
                right: 0,
                bottom: 0,
                // Positioned (not Transform + OverflowBox) so hit testing works
                // anywhere in the scrolled content, not just its first screen.
                child: AnimatedBuilder(
                  animation: scroll,
                  builder: (context, child) => Stack(
                    clipBehavior: widgets.Clip.hardEdge,
                    children: [
                      Positioned(
                        left: -scrollX(),
                        top: -_scrollY.value,
                        width: contentWidth,
                        height: contentHeight,
                        child: child!,
                      ),
                    ],
                  ),
                  child: RepaintBoundary(
                    child: Stack(
                      clipBehavior: widgets.Clip.none,
                      children: [
                        for (final r in rows) _rowBackground(r, contentWidth),
                        for (final r in rows)
                          for (final clip in r.track.clips) _clipWidget(project, r, clip, scroll),
                        ..._transitionButtons(project, rows),
                        if (g != null && g.kind == _GestureKind.move) _floatingGhost(project, g, rows),
                        ..._addButtons(project, rows),
                        if (project.isEmpty) _emptyHint(rows),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.showTrackHeaders)
                Positioned(
                  left: 0,
                  top: rulerHeight,
                  width: headerW,
                  bottom: 0,
                  child: ClipRect(child: _headers(rows)),
                ),
              Positioned(
                left: headerW,
                top: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([c.playheadUs, scroll]),
                    builder: (context, _) => CustomPaint(
                      painter: _OverlayPainter(
                        playheadX: viewX(c.playheadUs.value),
                        snapX: g?.snappedTo == null ? null : viewX(g!.snappedTo!),
                        rulerHeight: rulerHeight,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rowBackground(_Row r, double width) => Positioned(
    left: 0,
    top: r.top,
    width: width,
    height: r.height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: r.track.kind == TrackKind.audio ? Palette.laneAlt : Palette.lane,
        border: r.track.magnetic ? Border(left: BorderSide(color: Palette.accent, width: 2)) : null,
      ),
    ),
  );

  Widget _clipWidget(Project project, _Row row, Clip clip, Listenable scroll) {
    final g = _gesture;
    final isDragged = g != null && g.kind == _GestureKind.move && g.clip.id == clip.id;
    final selected = c.selection.value.contains(clip.id);
    final left = contentX(clip.startUs);
    final width = math.max(4.0, clip.durationUs / usPerSecond * pps);
    final asset = project.assetOf(clip);
    final isMain = identical(row.track, project.mainTrack) || row.track.id == project.mainTrack?.id;
    return Positioned(
      key: ValueKey('clip-${clip.id}'),
      left: left,
      top: row.top,
      width: width,
      height: row.height,
      child: Opacity(
        opacity: isDragged ? 0.35 : 1,
        child: _ClipTile(
          clip: clip,
          track: row.track,
          asset: asset,
          isMain: isMain,
          selected: selected && !isDragged,
          pps: pps,
          controller: c,
          scroll: scroll,
          visibleRange: () {
            final viewLeft = scrollX() - left;
            return (viewLeft, viewLeft + areaW);
          },
          onTap: () {
            final additive = HardwareKeyboard.instance.isShiftPressed || HardwareKeyboard.instance.isControlPressed;
            c.select(clip.id, additive: additive);
          },
          onLongPressStart: (pos) => _startGesture(_GestureKind.move, clip, row.track, pos),
          onLongPressMove: _updateGesture,
          onLongPressEnd: _endGesture,
          onMouseDown: (pos) {
            _armedMouse = _ClipGesture(
              kind: _GestureKind.move,
              clip: clip,
              track: row.track,
              grabOffsetUs: 0,
              grabDy: 0,
            );
            _armedAt = pos;
            c.select(clip.id, additive: HardwareKeyboard.instance.isShiftPressed);
          },
          onTrimStart: (edge, pos) => _startGesture(
            edge == TrimEdge.start ? _GestureKind.trimStart : _GestureKind.trimEnd,
            clip,
            row.track,
            pos,
          ),
        ),
      ),
    );
  }

  Widget _floatingGhost(Project project, _ClipGesture g, List<_Row> rows) {
    final width = math.max(4.0, g.clip.durationUs / usPerSecond * pps);
    final top = (g.pointerY - g.grabDy).clamp(0.0, _contentHeight(rows));
    final asset = project.assetOf(g.clip) ?? c.current.assetOf(g.clip);
    return Positioned(
      left: contentX(g.ghostStartUs),
      top: top,
      width: width,
      height: g.track.kind == TrackKind.audio ? audioRowH : videoRowH,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 12, offset: const Offset(0, 4)),
            ],
          ),
          child: _ClipBody(
            clip: g.clip,
            asset: asset,
            isMain: false,
            pps: pps,
            controller: c,
            scroll: Listenable.merge([c.playheadUs, _scrollX]),
            visibleRange: () => (0, width),
            highlighted: true,
          ),
        ),
      ),
    );
  }

  /// A small button on every cut of the main track to add/edit a transition.
  List<Widget> _transitionButtons(Project project, List<_Row> rows) {
    final main = project.mainTrack;
    final row = rows.where((r) => r.track.id == main?.id).firstOrNull;
    if (row == null || main == null || main.locked || _gesture != null) return const [];
    const size = 24.0;
    return [
      for (var i = 1; i < main.clips.length; i++)
        () {
          final clip = main.clips[i];
          final prev = main.clips[i - 1];
          final t = clip.transitionIn;
          final cutUs = t == null ? clip.startUs : (clip.startUs + prev.endUs) ~/ 2;
          return Positioned(
            key: ValueKey('transition-${clip.id}'),
            left: contentX(cutUs) - size / 2,
            top: row.top + (row.height - size) / 2,
            width: size,
            height: size,
            child: Material(
              color: t == null ? Palette.surfaceHigher : Palette.accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
                side: BorderSide(color: t == null ? Palette.outlineStrong : Palette.accent),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => showAdaptivePanel<void>(
                  context,
                  title: 'Transition',
                  barrierColor: Colors.black26,
                  builder: (_) => TransitionPanel(controller: c, clipId: clip.id),
                ),
                child: Icon(
                  t == null ? Icons.compare_arrows : transitionIcon(t.type),
                  size: 15,
                  color: t == null ? Palette.text : Palette.onAccent,
                ),
              ),
            ),
          );
        }(),
    ];
  }

  List<Widget> _addButtons(Project project, List<_Row> rows) {
    if (!fixed || project.isEmpty) return const [];
    final main = project.mainTrack;
    final row = rows.where((r) => r.track.id == main?.id).firstOrNull;
    if (row == null) return const [];
    return [
      Positioned(
        left: contentX(main!.endUs) + 10,
        top: row.top + (row.height - 40) / 2,
        width: 40,
        height: 40,
        child: Material(
          color: Palette.accent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => c.importMedia(MediaPickRequest.visual),
            child: Icon(Icons.add, color: Palette.onAccent),
          ),
        ),
      ),
    ];
  }

  Widget _emptyHint(List<_Row> rows) {
    final row = rows.isEmpty ? null : rows.first;
    return Positioned(
      left: leadPad - (fixed ? 0 : 0),
      top: row?.top ?? newTrackZone,
      height: videoRowH,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        onPressed: () => c.importMedia(MediaPickRequest.all),
        icon: const Icon(Icons.add),
        label: const Text('Add media'),
      ),
    );
  }

  Widget _headers(List<_Row> rows) {
    var videoNumber = rows.where((r) => r.track.kind == TrackKind.video).length;
    var audioNumber = 0;
    return AnimatedBuilder(
      animation: _scrollY,
      builder: (context, _) => Stack(
        clipBehavior: widgets.Clip.none,
        children: [
          for (final r in rows)
            Positioned(
              left: 0,
              right: 0,
              top: r.top - _scrollY.value,
              height: r.height,
              child: _TrackHeader(
                track: r.track,
                label: r.track.kind == TrackKind.video
                    ? (r.track.magnetic ? 'V1' : 'V${videoNumber--}')
                    : 'A${++audioNumber}',
                controller: c,
              ),
            ),
        ],
      ),
    );
  }
}

class _OverlayPainter extends CustomPainter {
  _OverlayPainter({required this.playheadX, required this.snapX, required this.rulerHeight});

  final double playheadX;
  final double? snapX;
  final double rulerHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (snapX != null) {
      canvas.drawLine(
        Offset(snapX!, rulerHeight),
        Offset(snapX!, size.height),
        Paint()
          ..color = Palette.snap
          ..strokeWidth = 1.5,
      );
    }
    final p = Paint()
      ..color = Palette.playhead
      ..strokeWidth = 2;
    canvas.drawLine(Offset(playheadX, 6), Offset(playheadX, size.height), p);
    final head = Path()
      ..moveTo(playheadX - 6, 0)
      ..lineTo(playheadX + 6, 0)
      ..lineTo(playheadX + 6, 6)
      ..lineTo(playheadX, 12)
      ..lineTo(playheadX - 6, 6)
      ..close();
    canvas.drawPath(head, p);
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.playheadX != playheadX || old.snapX != snapX || old.rulerHeight != rulerHeight;
}

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({required this.track, required this.label, required this.controller});

  final Track track;
  final String label;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final isVideo = track.kind == TrackKind.video;
    Widget toggle(IconData on, IconData off, bool active, String tip, VoidCallback onTap) => IconButton(
      tooltip: tip,
      iconSize: 15,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      onPressed: onTap,
      isSelected: active,
      icon: Icon(active ? on : off, color: active ? Palette.accentText : Palette.textMuted),
    );
    return Container(
      margin: const EdgeInsets.only(right: 4, bottom: 1),
      padding: const EdgeInsets.only(left: 0, right: 4),
      decoration: BoxDecoration(
        color: Palette.surfaceHigh,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
        border: Border(left: BorderSide(color: isVideo ? Palette.videoClip : Palette.audioClip, width: 3)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: track.magnetic ? Palette.accentText : Palette.text,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
          if (isVideo)
            toggle(
              Icons.visibility_off_outlined,
              Icons.visibility_outlined,
              track.hidden,
              track.hidden ? 'Show track' : 'Hide track',
              () => controller.updateTrack(track.id, (t) => t.copyWith(hidden: !t.hidden), 'Hide track'),
            ),
          toggle(
            Icons.volume_off_outlined,
            Icons.volume_up_outlined,
            track.muted,
            track.muted ? 'Unmute track' : 'Mute track',
            () => controller.updateTrack(track.id, (t) => t.copyWith(muted: !t.muted), 'Mute track'),
          ),
          toggle(
            Icons.lock_outline,
            Icons.lock_open_outlined,
            track.locked,
            track.locked ? 'Unlock track' : 'Lock track',
            () => controller.updateTrack(track.id, (t) => t.copyWith(locked: !t.locked), 'Lock track'),
          ),
        ],
      ),
    );
  }
}

class _ClipTile extends StatelessWidget {
  const _ClipTile({
    required this.clip,
    required this.track,
    required this.asset,
    required this.isMain,
    required this.selected,
    required this.pps,
    required this.controller,
    required this.scroll,
    required this.visibleRange,
    required this.onTap,
    required this.onLongPressStart,
    required this.onLongPressMove,
    required this.onLongPressEnd,
    required this.onMouseDown,
    required this.onTrimStart,
  });

  final Clip clip;
  final Track track;
  final MediaAsset? asset;
  final bool isMain;
  final bool selected;
  final double pps;
  final EditorController controller;
  final Listenable scroll;
  final (double, double) Function() visibleRange;
  final VoidCallback onTap;
  final void Function(Offset global) onLongPressStart;
  final void Function(Offset global) onLongPressMove;
  final VoidCallback onLongPressEnd;
  final void Function(Offset global) onMouseDown;
  final void Function(TrimEdge edge, Offset global) onTrimStart;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: widgets.Clip.none,
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: (e) {
              if (e.kind == PointerDeviceKind.mouse && e.buttons == kPrimaryButton) onMouseDown(e.position);
            },
            child: GestureDetector(
              onTap: onTap,
              onLongPressStart: (d) => onLongPressStart(d.globalPosition),
              onLongPressMoveUpdate: (d) => onLongPressMove(d.globalPosition),
              onLongPressEnd: (_) => onLongPressEnd(),
              child: _ClipBody(
                clip: clip,
                asset: asset,
                isMain: isMain,
                pps: pps,
                controller: controller,
                scroll: scroll,
                visibleRange: visibleRange,
                highlighted: selected,
                locked: track.locked,
              ),
            ),
          ),
        ),
        if (selected && !track.locked) ...[
          Positioned(
            left: -_TimelineViewState.handleWidth / 2,
            top: 0,
            bottom: 0,
            width: _TimelineViewState.handleWidth,
            child: _TrimHandle(left: true, onDown: (pos) => onTrimStart(TrimEdge.start, pos)),
          ),
          Positioned(
            right: -_TimelineViewState.handleWidth / 2,
            top: 0,
            bottom: 0,
            width: _TimelineViewState.handleWidth,
            child: _TrimHandle(left: false, onDown: (pos) => onTrimStart(TrimEdge.end, pos)),
          ),
        ],
      ],
    );
  }
}

class _TrimHandle extends StatelessWidget {
  const _TrimHandle({required this.left, required this.onDown});

  final bool left;
  final void Function(Offset global) onDown;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => onDown(e.position),
        child: Center(
          child: Container(
            width: 10,
            decoration: BoxDecoration(
              color: Palette.selection,
              borderRadius: BorderRadius.horizontal(
                left: left ? const Radius.circular(5) : Radius.zero,
                right: left ? Radius.zero : const Radius.circular(5),
              ),
            ),
            child: Icon(left ? Icons.chevron_left : Icons.chevron_right, size: 12, color: Palette.onAccent),
          ),
        ),
      ),
    );
  }
}

class _ClipBody extends StatelessWidget {
  const _ClipBody({
    required this.clip,
    required this.asset,
    required this.isMain,
    required this.pps,
    required this.controller,
    required this.scroll,
    required this.visibleRange,
    required this.highlighted,
    this.locked = false,
  });

  final Clip clip;
  final MediaAsset? asset;
  final bool isMain;
  final double pps;
  final EditorController controller;
  final Listenable scroll;
  final (double, double) Function() visibleRange;
  final bool highlighted;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final asset = this.asset;
    final isAudio = asset?.kind == MediaKind.audio;
    final base = clip.kind == ClipKind.solid
        ? Color(clip.color)
        : clip.kind == ClipKind.text
        ? Palette.textClip
        : clip.kind == ClipKind.sticker
        ? Palette.stickerClip
        : clip.kind == ClipKind.adjustment
        ? Palette.adjustmentClip
        : isAudio
        ? Palette.audioClip
        : isMain
        ? Palette.videoClip
        : Palette.overlayClip;
    final labelStyle = TextStyle(
      fontSize: 10,
      fontWeight: FontWeight.w500,
      color: Palette.clipText,
      fontFeatures: tabularFigures,
    );
    // Labels need some room; very short clips just show their colour.
    final roomy = clip.durationUs / usPerSecond * pps >= 56;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: highlighted
                ? Palette.selection
                : Colors.black.withValues(alpha: Palette.current.isDark ? 0.35 : 0.12),
            width: highlighted ? 2 : 1,
          ),
        ),
        child: ColoredBox(
          color: base,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (asset != null && asset.kind.isVisual)
                CustomPaint(
                  painter: ThumbStripPainter(
                    clip: clip,
                    asset: asset,
                    pps: pps,
                    cache: controller.thumbnails,
                    visibleRange: visibleRange,
                    repaint: Listenable.merge([controller.thumbnails.loaded, scroll]),
                  ),
                ),
              if (isAudio && asset != null)
                CustomPaint(
                  painter: WaveformPainter(
                    clip: clip,
                    peaks: () => controller.waveforms.peek(asset),
                    pps: pps,
                    muted: clip.muted,
                    visibleRange: visibleRange,
                    repaint: Listenable.merge([controller.waveforms.loaded, scroll]),
                  ),
                ),
              if (clip.kind == ClipKind.text)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 14, 6, 2),
                    child: Text(
                      clip.text?.text ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              if (clip.kind == ClipKind.sticker && clip.sticker?.kind == StickerKind.emoji)
                Padding(
                  padding: const EdgeInsets.only(left: 6, top: 12),
                  child: Text(clip.sticker!.value, style: const TextStyle(fontSize: 22)),
                ),
              if (highlighted)
                CustomPaint(
                  painter: KeyframeMarksPainter(clip: clip, pps: pps),
                ),
              if (roomy)
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  child: Container(
                    height: 17,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    color: Colors.black.withValues(alpha: 0.42),
                    child: Row(
                      children: [
                        if (clip.speedRamp != null)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.show_chart, size: 11, color: Palette.clipText),
                          ),
                        if (clip.reversedFrom != null)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.history, size: 11, color: Palette.clipText),
                          ),
                        if (clip.muted || (asset != null && asset.kind == MediaKind.video && !asset.hasAudio))
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.volume_off, size: 11, color: Palette.clipText),
                          ),
                        if (clip.speed != 1)
                          Container(
                            margin: const EdgeInsets.only(right: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: Palette.current.isDark ? 0.54 : 0.12),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text('${_speedLabel(clip.speed)}x', style: labelStyle),
                          ),
                        if (clip.kind == ClipKind.adjustment)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.tune, size: 11, color: Palette.clipText),
                          ),
                        if (clip.effects.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.auto_awesome, size: 11, color: Palette.clipText),
                          ),
                        if (clip.mask != null)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.gradient, size: 11, color: Palette.clipText),
                          ),
                        if (clip.blend != LayerBlend.normal)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.layers, size: 11, color: Palette.clipText),
                          ),
                        if (locked)
                          Padding(
                            padding: EdgeInsets.only(right: 3),
                            child: Icon(Icons.lock, size: 11, color: Palette.clipText),
                          ),
                        Expanded(
                          child: Text(
                            clip.name.isEmpty ? (asset?.name ?? 'Clip') : clip.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: labelStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (roomy)
                Positioned(
                  right: 4,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(formatClock(clip.durationUs, tenths: true), style: labelStyle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _speedLabel(double s) =>
      s == s.roundToDouble() ? s.toStringAsFixed(0) : s.toStringAsFixed(s < 1 ? 2 : 1);
}
