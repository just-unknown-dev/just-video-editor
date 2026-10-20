import 'package:flutter/material.dart' hide Clip;
import 'package:just_signals/just_signals.dart';
import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../../../app/theme.dart';
import '../editor_controller.dart';
import 'canvas_gizmo.dart';

/// The canvas: engine texture letterboxed to the project's aspect ratio.
class PreviewPanel extends StatelessWidget {
  const PreviewPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder2<Project, PreviewSession?>(
      signal1: controller.project,
      signal2: controller.preview,
      builder: (context, project, session, _) {
        return ColoredBox(
          color: Colors.black,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: AspectRatio(
                aspectRatio: project.settings.aspectRatio,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: Color(project.settings.backgroundColor)),
                      if (session?.textureId case final id?)
                        Texture(textureId: id, filterQuality: FilterQuality.medium)
                      else if (session?.view() case final view?)
                        view
                      else
                        const _NoEnginePlaceholder(),
                      if (project.isEmpty)
                        const Center(
                          child: Text('Add media to start', style: TextStyle(color: Palette.textMuted)),
                        ),
                      if (session != null)
                        ValueListenableBuilder<PreviewState>(
                          valueListenable: session.state,
                          builder: (context, state, _) => state.isBuffering && !project.isEmpty
                              ? const Center(
                                  child: SizedBox.square(
                                    dimension: 28,
                                    child: CircularProgressIndicator(strokeWidth: 2.5),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      CanvasGizmo(controller: controller),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NoEnginePlaceholder extends StatelessWidget {
  const _NoEnginePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Palette.surface,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Live preview is not available on this platform yet.\nTimeline editing works as usual.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Palette.textMuted),
          ),
        ),
      ),
    );
  }
}

/// Time readout and play/pause.
class TransportBar extends StatelessWidget {
  const TransportBar({super.key, required this.controller, this.leading = const [], this.trailing = const []});

  final EditorController controller;
  final List<Widget> leading;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 12),
          SignalBuilder2<int, Project>(
            signal1: controller.playheadUs,
            signal2: controller.project,
            builder: (context, playhead, project, _) => Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: formatClock(playhead, tenths: true),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: '  /  ${formatClock(project.durationUs, tenths: true)}',
                    style: const TextStyle(color: Palette.textMuted),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
          ...leading,
          const Spacer(),
          IconButton(
            tooltip: 'Previous frame',
            onPressed: () => controller.stepFrames(-1),
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          SignalBuilder<bool>(
            signal: controller.playing,
            builder: (context, playing, _) => IconButton.filled(
              tooltip: playing ? 'Pause' : 'Play',
              onPressed: controller.togglePlay,
              icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
          ),
          IconButton(
            tooltip: 'Next frame',
            onPressed: () => controller.stepFrames(1),
            icon: const Icon(Icons.skip_next_rounded),
          ),
          const Spacer(),
          ...trailing,
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}
