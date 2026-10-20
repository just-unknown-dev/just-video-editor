import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'color_editing.dart';
import 'editor_controller.dart';
import 'preview/canvas_gizmo.dart';

/// On-device AI tools: each runs an engine analysis (with a progress banner)
/// and turns the result into ordinary, undoable edits.
extension AiTools on EditorController {
  bool get aiBusy => aiTask.value != null;

  /// Runs [start]'s job under [label]; null if it failed or was cancelled.
  Future<T?> _run<T>(String label, Future<AnalysisJob<T>> Function() start) async {
    if (aiBusy) {
      notify('Another analysis is still running');
      return null;
    }
    try {
      final job = await start();
      aiTask.value = AiTask(label, job.progress, job.cancel);
      return await job.result;
    } on AnalysisCancelled {
      return null;
    } on VideoEngineException catch (e) {
      notify(e.message);
      return null;
    } finally {
      aiTask.value = null;
    }
  }

  ({Clip clip, MediaAsset asset})? _selectedMedia({bool video = true}) {
    final clip = selectedClip;
    final asset = clip == null ? null : assetOf(clip);
    if (clip == null || asset == null || (video && asset.kind != MediaKind.video)) {
      notify(video ? 'Select a video clip first' : 'Select a clip first');
      return null;
    }
    return (clip: clip, asset: asset);
  }

  /// Timeline time of [sourceUs] in [clip] (constant speed).
  int _timelineOf(Clip clip, int sourceUs) =>
      clip.startUs + ((sourceUs - clip.sourceStartUs) / clip.speed).round().clamp(0, clip.durationUs);

  // ---------------------------------------------------------------------------

  /// Cuts the quiet parts out of the selected clip.
  Future<void> removeSilences({double thresholdDb = -38, int minSilenceUs = 600000}) async {
    final target = _selectedMedia(video: false);
    if (target == null) return;
    final (:clip, :asset) = target;
    if (!asset.hasAudio) {
      notify('This clip has no sound');
      return;
    }
    final peaks = await waveforms.get(asset.uri);
    if (peaks == null) {
      notify('Could not read the sound of this clip');
      return;
    }
    final ranges = SilenceDetector.find(
      peaks,
      50,
      startUs: clip.sourceStartUs,
      endUs: clip.sourceEndUs,
      thresholdDb: thresholdDb,
      minSilenceUs: minSilenceUs,
    );
    if (ranges.isEmpty) {
      notify('No silences found');
      return;
    }
    final timeline = [for (final (a, b) in ranges) (_timelineOf(clip, a), _timelineOf(clip, b))];
    execute(CutRanges(clip.id, timeline));
    final removed = timeline.fold<int>(0, (s, r) => s + r.$2 - r.$1);
    notify('Removed ${ranges.length} silences (${(removed / usPerSecond).toStringAsFixed(1)} s)');
  }

  /// Splits the selected clip wherever the shot changes.
  Future<void> splitScenes({double sensitivity = 0.5}) async {
    final target = _selectedMedia();
    if (target == null) return;
    final (:clip, :asset) = target;
    final cuts = await _run(
      'Finding scenes',
      () => engine.detectScenes(
        asset.uri,
        startUs: clip.sourceStartUs,
        endUs: clip.sourceEndUs,
        sensitivity: sensitivity,
      ),
    );
    if (cuts == null) return;
    final times = [
      for (final c in cuts)
        if (c > clip.sourceStartUs && c < clip.sourceEndUs) _timelineOf(clip, c),
    ];
    if (times.isEmpty) {
      notify('No scene changes found');
      return;
    }
    if (current.clipById(clip.id) == null) return;
    execute(SplitAtTimes(clip.id, times));
    notify('Split into ${times.length + 1} scenes');
  }

  /// Keeps the subject and removes the background of the selected clip.
  Future<void> removeBackground({double fps = 15}) async {
    final target = _selectedMedia();
    if (target == null) return;
    final (:clip, :asset) = target;
    final matte = await _run(
      'Removing background',
      () => engine.buildMatte(asset.uri, startUs: clip.sourceStartUs, endUs: clip.sourceEndUs, fps: fps),
    );
    if (matte == null || current.clipById(clip.id) == null) return;
    select(clip.id);
    updateSelected((c) {
      final existing = typedEffect(c, EffectCatalog.matte.type);
      final effect = (existing ?? EffectCatalog.matte.create(newId('e'))).copyWith(resource: matte);
      return c.copyWith(
        effects: [
          for (final e in c.effects)
            if (e.type != EffectCatalog.matte.type) e,
          effect,
        ],
      );
    }, label: 'Remove background');
  }

  /// Follows the main face so the selected clip stays framed on this canvas.
  Future<void> autoReframe() async {
    final target = _selectedMedia();
    if (target == null) return;
    final (:clip, :asset) = target;
    final faces = await _run(
      'Finding the subject',
      () => engine.detectFaces(asset.uri, startUs: clip.sourceStartUs, endUs: clip.sourceEndUs),
    );
    if (faces == null || current.clipById(clip.id) == null) return;
    if (faces.isEmpty) notify('No face found; the clip is centred instead');
    execute(ApplyReframe(clip.id, [for (final f in faces) (sourceUs: f.timeUs, x: f.x, y: f.y)]));
  }

  /// Makes the selected overlay (text, sticker, picture) follow whatever it
  /// covers in the video beneath it, from the playhead on.
  Future<void> trackMotion() async {
    // Geometry in project pixels: only proportions matter.
    final canvas = Size(current.settings.width.toDouble(), current.settings.height.toDouble());
    final graphic = selectedClip;
    if (graphic == null) return;
    final t = playheadUs.value;
    if (!graphic.containsTime(t)) {
      notify('Move the playhead over the clip, on the thing it should follow');
      return;
    }
    // The topmost video beneath the overlay at the playhead.
    final project = current;
    final ref = project.findClip(graphic.id)!;
    Clip? base;
    MediaAsset? baseAsset;
    for (var i = ref.trackIndex - 1; i >= 0 && base == null; i--) {
      final track = project.tracks[i];
      if (track.kind != TrackKind.video || track.hidden) continue;
      final c = track.clipAt(t);
      final a = c == null ? null : project.assetOf(c);
      if (c != null && a != null && a.kind == MediaKind.video) {
        base = c;
        baseAsset = a;
      }
    }
    if (base == null || baseAsset == null) {
      notify('There is no video under this clip to follow');
      return;
    }
    final video = base;
    final videoAsset = baseAsset;
    ClipQuad? quadOf(int at) => ClipQuad.of(video, videoAsset, canvas, at);
    final graphicQuad = _overlayQuad(graphic, canvas, t);
    final baseQuad = quadOf(t);
    if (graphicQuad == null || baseQuad == null) return;
    // The overlay's footprint in the video's frame (0..1), clamped to a sane size.
    final centre = _toSource(baseQuad, graphicQuad.center);
    final w = (graphicQuad.size.width / baseQuad.size.width).clamp(0.04, 0.4);
    final h = (graphicQuad.size.height / baseQuad.size.height).clamp(0.04, 0.4);
    final endUs = math.min(graphic.endUs, base.endUs);
    final points = await _run(
      'Tracking motion',
      () => engine.trackRegion(
        baseAsset!.uri,
        startUs: base!.sourceTimeAt(t),
        endUs: base.sourceTimeAt(endUs - 1),
        x: centre.dx,
        y: centre.dy,
        w: w,
        h: h,
      ),
    );
    if (points == null || points.length < 2 || current.clipById(graphic.id) == null) return;
    final path = <({int localUs, double x, double y, double confidence})>[];
    for (final p in points) {
      final timeline = _timelineOf(base, p.timeUs);
      final q = quadOf(timeline);
      if (q == null) continue;
      final onCanvas = _fromSource(q, Offset(p.x, p.y));
      path.add((
        localUs: timeline - graphic.startUs,
        x: onCanvas.dx / canvas.width,
        y: onCanvas.dy / canvas.height,
        confidence: p.confidence,
      ));
    }
    select(graphic.id);
    execute(FollowPath(graphic.id, path));
  }

  ClipQuad? _overlayQuad(Clip clip, Size canvas, int t) {
    final h = current.settings.height;
    final key = clip.text != null
        ? GraphicKeys.text(clip.text!, h)
        : clip.sticker != null
        ? GraphicKeys.sticker(clip.sticker!, h)
        : null;
    final drawn = key == null ? null : graphics.lookup(key);
    return ClipQuad.of(
      clip,
      assetOf(clip),
      canvas,
      t,
      natural: drawn == null ? null : (drawn.width, drawn.height),
      projectWidth: current.settings.width,
    );
  }

  /// Canvas point → fraction of [q]'s source frame.
  static Offset _toSource(ClipQuad q, Offset p) {
    final r = -q.rotationDeg * math.pi / 180;
    final d = p - q.center;
    final x = d.dx * math.cos(r) - d.dy * math.sin(r);
    final y = d.dx * math.sin(r) + d.dy * math.cos(r);
    return Offset(0.5 + x / q.size.width, 0.5 + y / q.size.height);
  }

  /// Fraction of [q]'s source frame → canvas point.
  static Offset _fromSource(ClipQuad q, Offset f) {
    final r = q.rotationDeg * math.pi / 180;
    final x = (f.dx - 0.5) * q.size.width;
    final y = (f.dy - 0.5) * q.size.height;
    return q.center + Offset(x * math.cos(r) - y * math.sin(r), x * math.sin(r) + y * math.cos(r));
  }

  /// Captions for every clip with speech on the main track and audio tracks.
  Future<void> autoCaptions({String? language}) async {
    final project = current;
    final sources = <(Clip, MediaAsset)>[];
    for (final track in project.tracks) {
      final isMain = identical(track, project.mainTrack);
      if (!isMain && track.kind != TrackKind.audio) continue;
      if (track.muted) continue;
      for (final clip in track.clips) {
        final asset = project.assetOf(clip);
        if (asset != null && asset.hasAudio && !clip.muted) sources.add((clip, asset));
      }
    }
    if (sources.isEmpty) {
      notify('There is no speech to caption');
      return;
    }
    if (!await engine.requestMicrophone()) {
      notify('Captions need the microphone permission (the speech service requires it; nothing is recorded)');
      return;
    }
    final cues = <CaptionCue>[];
    var onDevice = true;
    for (final (clip, asset) in sources) {
      final transcript = await _run(
        'Captions ${sources.indexOf((clip, asset)) + 1}/${sources.length}',
        () => engine.transcribe(asset.uri, startUs: clip.sourceStartUs, endUs: clip.sourceEndUs, language: language),
      );
      if (transcript == null) return;
      onDevice &= transcript.onDevice;
      for (final s in transcript.segments) {
        cues.add((startUs: _timelineOf(clip, s.startUs), endUs: _timelineOf(clip, s.endUs), text: s.text));
      }
    }
    if (cues.isEmpty) {
      notify('No speech recognised');
      return;
    }
    execute(AddCaptions(cues));
    notify(
      onDevice
          ? 'Added ${cues.length} captions'
          : 'Added ${cues.length} captions (recognised online: no offline speech pack on this device yet)',
    );
  }

  /// Speaks [text] and adds it as an audio clip at [atUs] (default: playhead).
  Future<void> addSpeech(String text, {SpeechVoice? voice, double rate = 1, double pitch = 1, int? atUs}) async {
    if (text.trim().isEmpty) return;
    busy.value = true;
    try {
      final speech = await engine.synthesizeSpeech(text, voice: voice?.id, rate: rate, pitch: pitch);
      final probe = await engine.probe(speech.uri);
      final name = text.length > 24 ? '${text.substring(0, 24)}…' : text;
      final asset = probe.toAsset(id: newId('a'), uri: speech.uri).copyWith(name: 'Speech: $name');
      final add = AddMedia([asset], atUs: atUs ?? playheadUs.value);
      execute(add, select: {add.clipIds.single});
    } on VideoEngineException catch (e) {
      notify(e.message);
    } finally {
      busy.value = false;
    }
  }
}
