import 'package:flutter/foundation.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../../ai/model_catalog.dart';
import '../../ai/model_store.dart';
import '../../app/services.dart';
import 'ai_tools.dart';
import 'editor_controller.dart';

/// Video generation with downloaded open models: the result is an ordinary
/// clip, added with one undoable edit.
extension GenerationTools on EditorController {
  /// Generates [seconds] of video with [model] and adds it: at the playhead,
  /// or right after the selected clip when continuing it.
  ///
  /// [mode] picks the start: nothing ([VideoMode.text]), [pictureUri] or the
  /// selected clip's frame at the playhead ([VideoMode.picture]), or the
  /// selected clip's last frame ([VideoMode.extend]).
  Future<void> generateVideo({
    required VideoModel model,
    required VideoMode mode,
    required String prompt,
    required VideoQuality quality,
    required VideoShape shape,
    required double seconds,
    String? pictureUri,
    bool fullDecoder = false,
  }) async {
    if (aiBusy) {
      notify('Another AI task is still running');
      return;
    }
    if (prompt.trim().isEmpty) {
      notify('Describe the video first');
      return;
    }
    final store = service<ModelStore>();
    var atUs = playheadUs.value;
    var overlay = false;
    String? start;
    final detail = ValueNotifier('Starting');
    final starting = ValueNotifier(0.0);
    VideoGenerationJob? job;
    var cancelled = false;
    void stopIfCancelled() {
      if (cancelled) throw const AnalysisCancelled();
    }

    // Take the banner now: getting the start frame takes a moment, and
    // Generate must not start a second job meanwhile.
    aiTask.value = AiTask('Generating video', starting, () async {
      cancelled = true;
      await job?.cancel();
    }, detail: detail);
    try {
      switch (mode) {
        case VideoMode.text:
          break;
        case VideoMode.picture:
          if (pictureUri != null) {
            start = pictureUri;
          } else {
            final clip = selectedClip;
            final asset = clip == null ? null : assetOf(clip);
            if (clip == null || asset == null || !asset.kind.isVisual) {
              notify('Select a video or picture clip, or choose a picture');
              return;
            }
            start = asset.kind == MediaKind.image
                ? asset.uri
                : (await engine.extractFrame(asset.uri, clip.sourceTimeAt(atUs.clamp(clip.startUs, clip.endUs - 1)))).uri;
          }
        case VideoMode.extend:
          final clip = selectedClip;
          final asset = clip == null ? null : assetOf(clip);
          if (clip == null || asset == null || !asset.kind.isVisual) {
            notify('Select the clip to continue');
            return;
          }
          start = asset.kind == MediaKind.image
              ? asset.uri
              : (await engine.extractFrame(asset.uri, clip.sourceTimeAt(clip.endUs - 1))).uri;
          atUs = clip.endUs;
          overlay = !identical(current.findClip(clip.id)?.track, current.mainTrack);
      }
      stopIfCancelled();
      final request = await store.request(
        model,
        prompt: prompt.trim(),
        quality: quality,
        shape: shape,
        seconds: seconds,
        startImageUri: start,
        fullDecoder: fullDecoder,
      );
      if (request == null) {
        notify('Download ${model.name} and the generation runtime first');
        return;
      }
      final started = job = await engine.generateVideo(request);
      if (cancelled) await started.cancel();
      void describe() => detail.value = describeStage(started.stage.value);
      describe();
      started.stage.addListener(describe);
      aiTask.value = AiTask('Generating video', started.progress, started.cancel, detail: detail);
      final video = await started.result;
      final probe = await engine.probe(video.uri);
      final short = prompt.trim().length > 24 ? '${prompt.trim().substring(0, 24)}…' : prompt.trim();
      final asset = probe.toAsset(id: newId('a'), uri: video.uri).copyWith(name: 'AI: $short');
      final add = AddMedia([asset], atUs: atUs, asOverlay: overlay);
      execute(add, select: {add.clipIds.single});
      notify('Video ready (${_duration(video.elapsedMs ~/ 1000)})');
    } on AnalysisCancelled {
      // Nothing to add.
    } on VideoEngineException catch (e) {
      notify(e.message);
    } finally {
      aiTask.value = null;
      detail.dispose();
      starting.dispose();
    }
  }
}

/// A short line for the progress banner.
String describeStage(GenerationStage s) => switch (s.phase) {
  GenerationPhase.waiting => 'Waiting for the last video to stop',
  GenerationPhase.starting => 'Starting',
  GenerationPhase.loading => 'Loading the model',
  GenerationPhase.preparing => 'Reading the prompt',
  GenerationPhase.sampling when s.total > 0 && s.stepSeconds > 0 =>
    'Step ${s.completed} of ${s.total} · ${s.stepSeconds.toStringAsFixed(s.stepSeconds < 10 ? 1 : 0)} s each · '
        'about ${_duration(((s.total - s.completed) * s.stepSeconds).round())} left',
  GenerationPhase.sampling when s.total > 0 => 'Step ${s.completed} of ${s.total}',
  GenerationPhase.sampling => 'Making frames',
  GenerationPhase.decoding => 'Turning into pictures',
  GenerationPhase.saving => 'Saving',
};

String _duration(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return s == 0 || m >= 10 ? '$m min' : '$m min $s s';
}
