import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:material_ui/material_ui.dart' hide Clip;

import '../../../app/theme.dart';
import '../../../widgets/editor_panel.dart';
import '../../../widgets/thumbnail_image.dart';
import '../editor_controller.dart';
import '../preview/preview_panel.dart';
import '../source_monitor.dart';

/// Timecode, transport buttons and the duration under a monitor.
class MonitorTransport extends StatelessWidget {
  const MonitorTransport({
    super.key,
    required this.position,
    required this.playing,
    required this.durationUs,
    required this.frameRate,
    required this.onPlay,
    required this.onStep,
    required this.onSeek,
    this.extras = const [],
  });

  final Signal<int> position;
  final Signal<bool> playing;
  final int Function() durationUs;
  final FrameRate Function() frameRate;
  final VoidCallback onPlay;
  final ValueChanged<int> onStep;
  final ValueChanged<int> onSeek;
  final List<Widget> extras;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Palette.outline)),
      ),
      child: Row(
        children: [
          SignalBuilder<int>(
            signal: position,
            builder: (context, t, _) => SizedBox(
              width: 96,
              child: Text(
                formatTimecode(t, frameRate()),
                style: text.labelLarge?.copyWith(
                  color: Palette.accentText,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ...extras,
                  PanelIconButton(icon: Icons.first_page, tooltip: 'Go to start (Home)', onPressed: () => onSeek(0)),
                  PanelIconButton(icon: Icons.chevron_left, tooltip: 'Previous frame (←)', onPressed: () => onStep(-1)),
                  SignalBuilder<bool>(
                    signal: playing,
                    builder: (context, on, _) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: IconButton.filled(
                        tooltip: on ? 'Pause (Space)' : 'Play (Space)',
                        onPressed: onPlay,
                        iconSize: 22,
                        constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(backgroundColor: Palette.accent, foregroundColor: Palette.onAccent),
                        icon: Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Palette.onAccent),
                      ),
                    ),
                  ),
                  PanelIconButton(icon: Icons.chevron_right, tooltip: 'Next frame (→)', onPressed: () => onStep(1)),
                  PanelIconButton(
                    icon: Icons.last_page,
                    tooltip: 'Go to end (End)',
                    onPressed: () => onSeek(durationUs()),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 96,
            child: Text(
              formatTimecode(durationUs(), frameRate()),
              textAlign: TextAlign.right,
              style: text.labelLarge?.copyWith(color: Palette.textMuted, fontFeatures: tabularFigures),
            ),
          ),
        ],
      ),
    );
  }
}

/// The timeline's picture with its transport.
class ProgramMonitor extends StatelessWidget {
  const ProgramMonitor({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: PreviewPanel(controller: controller)),
        SignalBuilder<Project>(
          signal: controller.project,
          builder: (context, project, _) => MonitorTransport(
            position: controller.playheadUs,
            playing: controller.playing,
            durationUs: () => project.durationUs,
            frameRate: () => project.settings.frameRate,
            onPlay: controller.togglePlay,
            onStep: controller.stepFrames,
            onSeek: controller.seek,
          ),
        ),
      ],
    );
  }
}

/// One media item with in/out marks, inserted or overwritten into the
/// timeline at the playhead.
class SourceMonitorView extends StatelessWidget {
  const SourceMonitorView({super.key, required this.controller});

  final EditorController controller;

  SourceMonitor get source => controller.source;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder<MediaAsset?>(
      signal: source.asset,
      builder: (context, asset, _) {
        if (asset == null) {
          return const PanelPlaceholder(
            icon: Icons.movie_filter_outlined,
            title: 'Nothing in the Source monitor',
            message: 'Double-click media in the Project panel to view it, mark in and out, then insert or overwrite.',
          );
        }
        final rate = asset.frameRate > 0 ? FrameRate(asset.frameRate.round()) : FrameRate.fps30;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: Palette.monitor,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: asset.kind == MediaKind.audio
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.graphic_eq, size: 48, color: Palette.audioWave),
                              const SizedBox(height: 8),
                              Text(asset.name, style: TextStyle(color: Palette.textMuted)),
                            ],
                          )
                        : AspectRatio(
                            aspectRatio: asset.displayWidth > 0 && asset.displayHeight > 0
                                ? asset.displayWidth / asset.displayHeight
                                : 16 / 9,
                            child: asset.isStill
                                ? ThumbnailImage(uri: asset.uri, timeUs: 0, maxSize: 1280)
                                : SignalBuilder<PreviewSession?>(
                                    signal: source.session,
                                    builder: (context, session, _) => switch (session) {
                                      null => const SizedBox.shrink(),
                                      _ when session.textureId != null => Texture(
                                        textureId: session.textureId!,
                                        filterQuality: FilterQuality.medium,
                                      ),
                                      _ => session.view() ?? const SizedBox.shrink(),
                                    },
                                  ),
                          ),
                  ),
                ),
              ),
            ),
            _SourceScrubBar(source: source),
            MonitorTransport(
              position: source.positionUs,
              playing: source.playing,
              durationUs: () => source.durationUs,
              frameRate: () => rate,
              onPlay: source.togglePlay,
              onStep: source.stepFrames,
              onSeek: source.seek,
              extras: [
                PanelIconButton(icon: Icons.login, tooltip: 'Mark in (I)', onPressed: source.markIn),
                PanelIconButton(icon: Icons.logout, tooltip: 'Mark out (O)', onPressed: source.markOut),
                PanelIconButton(
                  icon: Icons.layers_clear_outlined,
                  tooltip: 'Clear marks',
                  onPressed: source.clearMarks,
                ),
                const SizedBox(width: 6),
                PanelIconButton(
                  icon: Icons.input,
                  tooltip: 'Insert at playhead (,)',
                  onPressed: () => controller.editFromSource(SourceEditMode.insert),
                ),
                PanelIconButton(
                  icon: Icons.move_to_inbox_outlined,
                  tooltip: 'Overwrite at playhead (.)',
                  onPressed: () => controller.editFromSource(SourceEditMode.overwrite),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The source's length with the marked range, a playhead and click/drag to seek.
class _SourceScrubBar extends StatelessWidget {
  const _SourceScrubBar({required this.source});

  final SourceMonitor source;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - 16;
          void seekAt(double x) {
            final d = source.durationUs;
            if (d <= 0 || width <= 0) return;
            source.seek(((x - 8) / width * d).round().clamp(0, d));
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => seekAt(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
            child: SignalConsumer(
              signals: [source.positionUs, source.inUs, source.outUs],
              builder: (context, _) => CustomPaint(
                size: Size(constraints.maxWidth, 22),
                painter: _ScrubPainter(
                  duration: source.durationUs,
                  position: source.positionUs.value,
                  inUs: source.inUs.value,
                  outUs: source.outUs.value,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ScrubPainter extends CustomPainter {
  _ScrubPainter({required this.duration, required this.position, required this.inUs, required this.outUs});

  final int duration;
  final int position;
  final int? inUs;
  final int? outUs;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 8.0;
    final w = size.width - pad * 2;
    final y = size.height / 2;
    double x(int t) => pad + (duration <= 0 ? 0 : t / duration * w);
    final track = RRect.fromLTRBR(pad, y - 2, pad + w, y + 2, const Radius.circular(2));
    canvas.drawRRect(track, Paint()..color = Palette.surfaceHigher);
    if (inUs != null || outUs != null) {
      final a = x(inUs ?? 0);
      final b = x(outUs ?? duration);
      canvas.drawRRect(
        RRect.fromLTRBR(a, y - 4, b, y + 4, const Radius.circular(2)),
        Paint()..color = Palette.accent.withValues(alpha: 0.45),
      );
      final mark = Paint()
        ..color = Palette.accentText
        ..strokeWidth = 2;
      if (inUs != null) canvas.drawLine(Offset(a, y - 7), Offset(a, y + 7), mark);
      if (outUs != null) canvas.drawLine(Offset(b, y - 7), Offset(b, y + 7), mark);
    }
    final p = x(position);
    canvas.drawLine(
      Offset(p, 2),
      Offset(p, size.height - 2),
      Paint()
        ..color = Palette.text
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      old.duration != duration || old.position != position || old.inUs != inUs || old.outUs != outUs;
}
