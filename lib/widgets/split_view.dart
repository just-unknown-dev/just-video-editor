import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/services.dart';
import '../app/theme.dart';
import '../data/app_settings.dart';

/// Panels side by side ([Axis.horizontal]) or stacked, with draggable
/// dividers between them. Positions are kept in [AppSettings.panelSplits]
/// under [storageKey], so each workspace remembers its arrangement.
class SplitView extends StatefulWidget {
  const SplitView({
    super.key,
    required this.axis,
    required this.children,
    required this.initial,
    required this.storageKey,
    this.minSizes,
    this.gap = 4,
  }) : assert(children.length == initial.length);

  final Axis axis;
  final List<Widget> children;

  /// Starting share of each child (summing to 1).
  final List<double> initial;
  final String storageKey;

  /// Smallest size of each child in pixels (default 120).
  final List<double>? minSizes;
  final double gap;

  @override
  State<SplitView> createState() => _SplitViewState();
}

class _SplitViewState extends State<SplitView> {
  final _settings = service<AppSettings>();

  /// Cumulative fractions at each divider.
  late List<double> _edges = _load();
  int? _dragging;
  int? _hovered;

  @override
  void didUpdateWidget(SplitView old) {
    super.didUpdateWidget(old);
    if (old.storageKey != widget.storageKey || old.children.length != widget.children.length) _edges = _load();
  }

  List<double> _defaults() {
    final out = <double>[];
    var sum = 0.0;
    for (var i = 0; i < widget.initial.length - 1; i++) {
      sum += widget.initial[i];
      out.add(sum);
    }
    return out;
  }

  List<double> _load() {
    final stored = _settings.panelSplits.value;
    final defaults = _defaults();
    return [for (var i = 0; i < defaults.length; i++) stored['${widget.storageKey}.$i'] ?? defaults[i]];
  }

  void _save() {
    _settings.panelSplits.value = {
      ..._settings.panelSplits.value,
      for (var i = 0; i < _edges.length; i++) '${widget.storageKey}.$i': _edges[i],
    };
  }

  double _min(int i) => widget.minSizes?[i] ?? 120;

  /// Edges in pixels, nudged so every child keeps its minimum size.
  List<double> _layout(double total) {
    final n = widget.children.length;
    final avail = total - widget.gap * (n - 1);
    final px = [for (final e in _edges) e * avail];
    for (var i = 0; i < px.length; i++) {
      final lo = (i == 0 ? 0 : px[i - 1]) + _min(i);
      px[i] = math.max(px[i], lo);
    }
    for (var i = px.length - 1; i >= 0; i--) {
      final hi = (i == px.length - 1 ? avail : px[i + 1]) - _min(i + 1);
      px[i] = math.min(px[i], hi);
    }
    return px;
  }

  void _drag(int i, double delta, double total) {
    final n = widget.children.length;
    final avail = total - widget.gap * (n - 1);
    if (avail <= 0) return;
    final px = _layout(total);
    final lo = (i == 0 ? 0 : px[i - 1]) + _min(i);
    final hi = (i == px.length - 1 ? avail : px[i + 1]) - _min(i + 1);
    final next = (px[i] + delta).clamp(lo, math.max(lo, hi));
    setState(() {
      _edges = [for (var k = 0; k < px.length; k++) (k == i ? next : px[k]) / avail];
    });
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.axis == Axis.horizontal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final total = horizontal ? constraints.maxWidth : constraints.maxHeight;
        final px = _layout(total);
        final n = widget.children.length;
        final avail = total - widget.gap * (n - 1);
        final children = <Widget>[];
        for (var i = 0; i < n; i++) {
          final start = i == 0 ? 0.0 : px[i - 1];
          final end = i == n - 1 ? avail : px[i];
          final size = math.max(0.0, end - start);
          children.add(
            SizedBox(width: horizontal ? size : null, height: horizontal ? null : size, child: widget.children[i]),
          );
          if (i < n - 1) children.add(_divider(i, total));
        }
        return Flex(direction: widget.axis, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      },
    );
  }

  Widget _divider(int i, double total) {
    final horizontal = widget.axis == Axis.horizontal;
    final active = _dragging == i || _hovered == i;
    return MouseRegion(
      cursor: horizontal ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hovered = i),
      onExit: (_) => setState(() => _hovered = null),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: horizontal ? (_) => setState(() => _dragging = i) : null,
        onHorizontalDragUpdate: horizontal ? (d) => _drag(i, d.delta.dx, total) : null,
        onHorizontalDragEnd: horizontal ? (_) => _endDrag() : null,
        onVerticalDragStart: horizontal ? null : (_) => setState(() => _dragging = i),
        onVerticalDragUpdate: horizontal ? null : (d) => _drag(i, d.delta.dy, total),
        onVerticalDragEnd: horizontal ? null : (_) => _endDrag(),
        onDoubleTap: () {
          setState(() => _edges = _defaults());
          _save();
        },
        child: SizedBox(
          width: horizontal ? widget.gap : null,
          height: horizontal ? null : widget.gap,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: horizontal ? 2 : 40,
              height: horizontal ? 40 : 2,
              decoration: BoxDecoration(
                color: active ? Palette.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _endDrag() {
    setState(() => _dragging = null);
    _save();
  }
}
