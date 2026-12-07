import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_signals/just_signals.dart';
import 'package:just_video_engine/just_video_engine.dart';

import '../../app/services.dart';
import '../../data/app_settings.dart';
import '../../data/project_repository.dart';
import '../../media/beat_detector.dart';
import '../../media/graphics_rasterizer.dart';
import '../../media/proxy_library.dart';
import '../../media/sound_library.dart';
import '../../media/thumbnail_cache.dart';
import '../../media/waveform_cache.dart';
import 'source_monitor.dart';

typedef HistoryInfo = ({bool canUndo, bool canRedo, String? undoLabel, String? redoLabel});

/// State and actions of one open project.
///
/// The project is immutable; every change goes through [execute] so it is
/// undoable, autosaved and pushed to the preview engine.
class EditorController {
  EditorController._(Project initial)
    : engine = service<VideoEngine>(),
      repository = service<ProjectRepository>(),
      thumbnails = service<ThumbnailCache>(),
      waveforms = service<WaveformCache>(),
      graphics = service<GraphicsRasterizer>(),
      settings = service<AppSettings>(),
      proxies = service<ProxyLibrary>(),
      project = Signal(initial, debugLabel: 'project');

  static Future<EditorController> open(Project project) async {
    final controller = EditorController._(project);
    await controller._init();
    return controller;
  }

  final VideoEngine engine;
  final ProjectRepository repository;
  final ThumbnailCache thumbnails;
  final WaveformCache waveforms;
  final GraphicsRasterizer graphics;
  final AppSettings settings;
  final ProxyLibrary proxies;
  final EditHistory _history = EditHistory();

  /// The Source monitor: one media item with in and out marks, edited into
  /// the timeline at the playhead.
  late final SourceMonitor source = SourceMonitor(engine, proxies: () => proxies.active);

  final Signal<Project> project;
  final Signal<Set<String>> selection = Signal(const <String>{});
  final Signal<int> playheadUs = Signal(0);
  final Signal<bool> playing = Signal(false);

  /// The playhead as the side panels follow it (the inspector, the keyframe
  /// graph). While the timeline plays or is scrubbed it moves a few times a
  /// second instead of every frame: those panels are too big to rebuild for
  /// every frame without starving input. Otherwise it follows at once.
  final Signal<int> panelTimeUs = Signal(0);
  Timer? _panelTimer;
  static const _panelInterval = Duration(milliseconds: 200);

  /// While the mask tool is open, canvas gestures edit the mask.
  final Signal<bool> maskEditing = Signal(false);
  final Signal<double> pixelsPerSecond = Signal(60);
  final Signal<HistoryInfo> history = Signal((canUndo: false, canRedo: false, undoLabel: null, redoLabel: null));
  final Signal<PreviewSession?> preview = Signal(null);
  final Signal<bool> busy = Signal(false);

  /// Short user-facing messages (shown as snack bars).
  final StreamController<String> _notices = StreamController.broadcast();
  Stream<String> get notices => _notices.stream;

  /// Shows a short message to the user (snack bar).
  void notify(String message) {
    if (!_notices.isClosed) _notices.add(message);
  }

  /// The running on-device analysis, if any (shown as a banner).
  final Signal<AiTask?> aiTask = Signal(null);

  late final Ticker _ticker = Ticker(_onTick);
  Timer? _saveTimer;
  Timer? _planTimer;
  bool _planInFlight = false;
  bool _planDirty = false;
  bool _seekInFlight = false;
  int? _pendingSeek;
  bool _scrubbing = false;
  bool _disposed = false;

  Project get current => project.value;
  int get durationUs => current.durationUs;

  Clip? get selectedClip {
    final ids = selection.value;
    return ids.length == 1 ? current.clipById(ids.first) : null;
  }

  Track? get selectedTrack {
    final ids = selection.value;
    return ids.length == 1 ? current.findClip(ids.first)?.track : null;
  }

  MediaAsset? assetOf(Clip clip) => current.assetOf(clip);

  Future<void> _init() async {
    final session = await engine.createPreview();
    preview.value = session;
    session.state.addListener(_onPreviewState);
    proxies.enabled.addListener(_onProxiesChanged);
    proxies.ready.addListener(_onProxiesChanged);
    playing.addListener(_onPlayingChanged);
    source.playing.addListener(_onPlayingChanged);
    playheadUs.addListener(_onPlayheadMoved);
    _requestProxies();
    await _sendPlan();
  }

  /// Thumbnails wait while either monitor plays, so they do not compete
  /// with it for decoding.
  void _onPlayingChanged() {
    thumbnails.paused = playing.value || source.playing.value;
    if (!playing.value) _syncPanelTime();
  }

  void _onPlayheadMoved() {
    if (playing.value || _scrubbing) {
      _panelTimer ??= Timer(_panelInterval, _syncPanelTime);
    } else {
      _syncPanelTime();
    }
  }

  void _syncPanelTime() {
    _panelTimer?.cancel();
    _panelTimer = null;
    panelTimeUs.value = playheadUs.value;
  }

  /// Proxies came or went (or were switched): the preview reloads its media.
  void _onProxiesChanged() {
    _requestProxies();
    _schedulePlan();
  }

  void _requestProxies() {
    if (proxies.enabled.value) proxies.request(current.assets.values);
  }

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  /// Applies [command] as one undo step. Returns whether anything changed.
  bool execute(EditCommand command, {Object? coalesceKey, Set<String>? select}) {
    final before = current;
    var after = command.apply(before);
    if (identical(after, before)) return false;
    after = after.copyWith(modifiedAtMs: DateTime.now().millisecondsSinceEpoch);
    _history.record(before, after, command.label, coalesceKey: coalesceKey);
    _setProject(after, select: select);
    return true;
  }

  void undo() {
    final label = _history.undoLabel;
    final p = _history.undo();
    if (p == null) return;
    _setProject(p);
    if (label != null) _notices.add('Undid $label');
  }

  void redo() {
    final label = _history.redoLabel;
    final p = _history.redo();
    if (p == null) return;
    _setProject(p);
    if (label != null) _notices.add('Redid $label');
  }

  /// Ends any merge of rapid edits (call when a slider drag ends).
  void sealHistory() => _history.seal();

  void _setProject(Project p, {Set<String>? select}) {
    project.value = p;
    final keep = (select ?? selection.value).where((id) => p.clipById(id) != null).toSet();
    if (keep.length != selection.value.length || select != null) selection.value = keep;
    if (playheadUs.value > p.durationUs) playheadUs.value = p.durationUs;
    history.value = (
      canUndo: _history.canUndo,
      canRedo: _history.canRedo,
      undoLabel: _history.undoLabel,
      redoLabel: _history.redoLabel,
    );
    if (proxies.enabled.value && !identical(p.assets, _proxiedAssets)) {
      _proxiedAssets = p.assets;
      proxies.request(p.assets.values);
    }
    _schedulePlan();
    _scheduleSave();
  }

  Map<String, MediaAsset>? _proxiedAssets;

  // ---------------------------------------------------------------------------
  // Preview sync
  // ---------------------------------------------------------------------------

  void _schedulePlan() {
    _planTimer?.cancel();
    _planTimer = Timer(const Duration(milliseconds: 60), _sendPlan);
  }

  Future<void> _sendPlan() async {
    final session = preview.value;
    if (session == null || _disposed) return;
    if (_planInFlight) {
      _planDirty = true;
      return;
    }
    _planInFlight = true;
    try {
      final plan = await compilePlan(forPreview: true);
      final structure = _structureKey(plan);
      if (structure == _lastStructure) {
        await session.updateLive(plan);
      } else {
        _lastStructure = structure;
        await session.setPlan(plan, positionUs: playheadUs.value);
      }
    } on VideoEngineException catch (e) {
      _notices.add('Preview: ${e.message}');
    } finally {
      _planInFlight = false;
    }
    if (_planDirty) {
      _planDirty = false;
      await _sendPlan();
    }
  }

  String? _lastStructure;

  /// Everything the compositor does not read live each frame (it reads
  /// transforms, crop, colour effects, masks, blend modes and solid colours).
  /// Equal keys mean the preview can update without rebuilding the composition.
  static String _structureKey(RenderPlan plan) {
    final json = plan.toJson();
    json.remove('backgroundColor');
    for (final kind in const ['videoLayers', 'audioLayers']) {
      for (final layer in json[kind]! as List) {
        for (final segment in (layer as Map)['segments'] as List) {
          final s = segment as Map<String, Object?>;
          s
            ..remove('transform')
            ..remove('crop')
            ..remove('effects')
            ..remove('mask')
            ..remove('blend')
            ..remove('color');
        }
      }
    }
    return jsonEncode(json);
  }

  /// The plan for the current project, with text and stickers drawn first.
  /// Previews play proxies when they are on; exports never do.
  Future<RenderPlan> compilePlan({bool forPreview = false}) async {
    final project = current;
    await graphics.ensure(project);
    return RenderPlan.compile(project, graphics: graphics.lookup, proxies: forPreview ? proxies.active : const {});
  }

  void _onPreviewState() {
    final session = preview.value;
    if (session == null) return;
    final state = session.state.value;
    if (playing.value != state.isPlaying) playing.value = state.isPlaying;
    if (state.isPlaying) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      if (!_scrubbing && !_seekInFlight && _pendingSeek == null) {
        playheadUs.value = state.positionUs.clamp(0, durationUs);
      }
    }
    if (state.error != null) _notices.add('Preview: ${state.error}');
  }

  void _onTick(Duration _) {
    final session = preview.value;
    if (session == null || _scrubbing) return;
    playheadUs.value = session.estimatedPositionUs.clamp(0, durationUs);
  }

  // ---------------------------------------------------------------------------
  // Transport
  // ---------------------------------------------------------------------------

  Future<void> togglePlay() => playing.value ? pause() : play();

  Future<void> play() async {
    if (durationUs <= 0) return;
    await preview.value?.play();
  }

  Future<void> pause() async => preview.value?.pause();

  void beginScrub() {
    _scrubbing = true;
    if (playing.value) unawaited(pause());
    unawaited(preview.value?.setScrubbing(true));
  }

  /// Moves the playhead and seeks, coalescing seeks while one is in flight.
  void scrubTo(int timeUs) {
    final t = timeUs.clamp(0, durationUs);
    playheadUs.value = t;
    _queueSeek(t);
  }

  void endScrub() {
    _scrubbing = false;
    _syncPanelTime();
    unawaited(preview.value?.setScrubbing(false));
  }

  void seek(int timeUs) {
    final t = timeUs.clamp(0, durationUs);
    playheadUs.value = t;
    _queueSeek(t);
  }

  void stepFrames(int frames) {
    final rate = current.settings.frameRate;
    seek(rate.timeOfFrame(rate.frameAt(playheadUs.value) + frames));
  }

  void _queueSeek(int timeUs) {
    _pendingSeek = timeUs;
    if (_seekInFlight) return;
    unawaited(_drainSeeks());
  }

  Future<void> _drainSeeks() async {
    final session = preview.value;
    while (_pendingSeek != null && session != null && !_disposed) {
      final target = _pendingSeek!;
      _pendingSeek = null;
      _seekInFlight = true;
      try {
        await session.seekTo(target);
      } catch (_) {}
      _seekInFlight = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  void select(String? clipId, {bool additive = false}) {
    if (clipId == null) {
      selection.value = const {};
    } else if (additive) {
      final next = {...selection.value};
      if (!next.remove(clipId)) next.add(clipId);
      selection.value = next;
    } else {
      selection.value = {clipId};
    }
  }

  void selectAll() => selection.value = {for (final c in current.allClips) c.id};

  // ---------------------------------------------------------------------------
  // High-level actions used by toolbars and shortcuts
  // ---------------------------------------------------------------------------

  /// Picks files, probes them and adds them at the playhead.
  Future<void> importMedia(MediaPickRequest request, {bool asOverlay = false}) async {
    final List<String> uris;
    try {
      uris = await engine.pickMedia(request);
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
      return;
    }
    if (uris.isEmpty) return;
    busy.value = true;
    try {
      final results = await Future.wait(
        uris.map((uri) async {
          try {
            final probe = await engine.probe(uri);
            return probe.toAsset(id: newId('a'), uri: uri);
          } catch (_) {
            return null;
          }
        }),
      );
      final assets = results.whereType<MediaAsset>().toList();
      final failed = results.length - assets.length;
      if (failed > 0) _notices.add('$failed file${failed == 1 ? '' : 's'} could not be read');
      if (assets.isEmpty) return;
      final add = AddMedia(assets, atUs: playheadUs.value, asOverlay: asOverlay);
      execute(add, select: {add.clipIds.last});
    } finally {
      busy.value = false;
    }
  }

  /// Shows [asset] in the Source monitor.
  Future<void> openInSource(MediaAsset asset) async {
    try {
      await source.open(asset);
    } on VideoEngineException catch (e) {
      _notices.add('Source: ${e.message}');
    }
  }

  /// Puts the Source monitor's marked range at the playhead: an insert
  /// pushes later clips along, an overwrite replaces what is there.
  void editFromSource(SourceEditMode mode) {
    final asset = source.asset.value;
    if (asset == null) {
      _notices.add('Open a clip in the Source monitor first');
      return;
    }
    final (start, end) = source.range;
    editAsset(asset, mode, sourceStartUs: start, sourceEndUs: end);
  }

  /// Puts `[sourceStartUs, sourceEndUs)` of [asset] (all of it by default)
  /// at the playhead, which then moves to the end of the new clip.
  void editAsset(MediaAsset asset, SourceEditMode mode, {int sourceStartUs = 0, int? sourceEndUs}) {
    final edit = EditSourceRange(
      asset: asset,
      sourceStartUs: sourceStartUs,
      sourceEndUs: sourceEndUs ?? asset.durationUs,
      atUs: playheadUs.value,
      mode: mode,
    );
    if (!execute(edit, select: {edit.clipId})) return;
    final placed = current.clipById(edit.clipId);
    if (placed != null) seek(placed.endUs);
  }

  /// Adds already-imported assets (from the media bin).
  void addAssets(List<MediaAsset> assets, {bool asOverlay = false}) {
    final add = AddMedia(assets, atUs: playheadUs.value, asOverlay: asOverlay);
    execute(add, select: {add.clipIds.last});
  }

  void addSolid(int argb, {int durationUs = 3 * usPerSecond}) {
    final clip = Clip(
      id: newId('c'),
      kind: ClipKind.solid,
      name: 'Colour',
      startUs: playheadUs.value,
      durationUs: durationUs,
      color: argb,
    );
    final p = Placement.ensureMainTrack(current);
    final main = p.mainTrack!;
    execute(_PlaceClip(clip, main.id), select: {clip.id});
  }

  void splitAtPlayhead() {
    final ids = selection.value;
    final t = playheadUs.value;
    final targets = ids.where((id) => current.clipById(id)?.containsTime(t) ?? false).toSet();
    final ok = execute(SplitAtTime(t, clipIds: targets.isEmpty ? null : targets));
    if (!ok) _notices.add('Move the playhead over a clip to split it');
  }

  void deleteSelection({bool ripple = false}) {
    if (selection.value.isEmpty) return;
    execute(DeleteClips(selection.value, ripple: ripple), select: const {});
  }

  void duplicateSelection() {
    final clip = selectedClip;
    if (clip == null) return;
    final dup = DuplicateClip(clip.id);
    execute(dup, select: {dup.copyId});
  }

  void setSpeed(double speed) {
    final clip = selectedClip;
    if (clip == null) return;
    execute(SetClipSpeed(clip.id, speed), coalesceKey: ('speed', clip.id));
  }

  /// Applies [update] to the selected clip (no timing changes).
  void updateSelected(Clip Function(Clip) update, {String label = 'Edit clip', Object? coalesceKey}) {
    final clip = selectedClip;
    if (clip == null) return;
    execute(UpdateClip(clip.id, update, label: label), coalesceKey: coalesceKey);
  }

  /// Time relative to [clip]'s start, clamped inside the clip.
  int localPlayhead(Clip clip) => (playheadUs.value - clip.startUs).clamp(0, clip.durationUs);

  void setVolume(double volume) => updateSelected(
    (c) => c.copyWith(volume: c.volume.withValueAt(localPlayhead(c), volume)),
    label: 'Volume',
    coalesceKey: ('volume', selectedClip?.id),
  );

  void toggleMute() => updateSelected((c) => c.copyWith(muted: !c.muted), label: 'Mute');

  void setFades({int? fadeInUs, int? fadeOutUs}) => updateSelected(
    (c) => c.copyWith(fadeInUs: fadeInUs, fadeOutUs: fadeOutUs),
    label: 'Fade',
    coalesceKey: ('fade', selectedClip?.id),
  );

  void addEffect(EffectSpec spec) {
    final clip = selectedClip;
    if (clip == null) return;
    final existing = clip.effects.where((e) => e.type == spec.type);
    if (existing.isNotEmpty) return;
    updateSelected((c) => c.copyWith(effects: [...c.effects, spec.create(newId('e'))]), label: 'Add ${spec.label}');
  }

  void removeEffect(String effectId) => updateSelected(
    (c) => c.copyWith(
      effects: [
        for (final e in c.effects)
          if (e.id != effectId) e,
      ],
    ),
    label: 'Remove effect',
  );

  void setEffectParam(String effectId, String key, double value) => updateSelected(
    (c) => c.copyWith(
      effects: [
        for (final e in c.effects)
          if (e.id == effectId)
            e.withParam(key, (e.params[key] ?? const AnimatedValue(0)).withValueAt(localPlayhead(c), value))
          else
            e,
      ],
    ),
    label: 'Adjust effect',
    coalesceKey: ('effect', effectId, key),
  );

  void toggleEffect(String effectId) => updateSelected(
    (c) => c.copyWith(effects: [for (final e in c.effects) e.id == effectId ? e.copyWith(enabled: !e.enabled) : e]),
    label: 'Toggle effect',
  );

  void updateTransform(ClipTransform Function(ClipTransform t, int localUs) update, {Object? coalesceKey}) =>
      updateSelected(
        (c) => c.copyWith(transform: update(c.transform, localPlayhead(c))),
        label: 'Transform',
        coalesceKey: coalesceKey ?? ('transform', selectedClip?.id),
      );

  void setAspect(AspectPreset preset) => execute(
    UpdateSettings(
      current.settings.copyWith(width: preset.width, height: preset.height),
      label: 'Canvas ${preset.label}',
    ),
  );

  void setBackground(int argb) =>
      execute(UpdateSettings(current.settings.copyWith(backgroundColor: argb), label: 'Background'));

  void setFrameRate(FrameRate rate) =>
      execute(UpdateSettings(current.settings.copyWith(frameRate: rate), label: 'Frame rate'));

  void rename(String name) => execute(RenameProject(name));

  void updateTrack(String trackId, Track Function(Track) update, String label) =>
      execute(UpdateTrack(trackId, update, label: label));

  void addMarkerAtPlayhead() => execute(AddMarker(playheadUs.value));

  // ---------------------------------------------------------------------------
  // Phase 1 tools
  // ---------------------------------------------------------------------------

  /// Shared across editors so clips can be pasted into another project.
  static ClipboardContent? clipboard;
  final Signal<bool> hasClipboard = Signal(clipboard != null);

  void setTransition(String incomingClipId, Transition? transition, {bool applyToAll = false}) => execute(
    SetTransition(incomingClipId, transition, applyToAll: applyToAll),
    coalesceKey: ('transition', incomingClipId),
  );

  void setSpeedRamp(SpeedRamp? ramp) {
    final clip = selectedClip;
    if (clip == null) return;
    execute(SetSpeedRamp(clip.id, ramp));
  }

  void setCrop(CropRect crop) => updateSelected(
    (c) => c.copyWith(crop: crop),
    label: 'Crop',
    coalesceKey: ('crop', selectedClip?.id),
  );

  void detachAudio() {
    final clip = selectedClip;
    if (clip == null) return;
    final detach = DetachAudio(clip.id);
    if (execute(detach, select: {detach.audioClipId})) {
      _notices.add('Audio moved to its own track');
    }
  }

  void copySelection() {
    if (selection.value.isEmpty) return;
    clipboard = ClipboardContent.of(current, selection.value);
    hasClipboard.value = true;
    _notices.add('Copied ${selection.value.length} clip${selection.value.length == 1 ? '' : 's'}');
  }

  void paste() {
    final content = clipboard;
    if (content == null || content.isEmpty) return;
    final paste = PasteClips(content, playheadUs.value);
    execute(paste, select: paste.newIds.toSet());
  }

  /// Slip: show a different part of the source without moving the clip.
  void slipSelected(int sourceStartUs) {
    final clip = selectedClip;
    if (clip == null) return;
    execute(SlipClip(clip.id, sourceStartUs), coalesceKey: ('slip', clip.id));
  }

  void rollEdit(String leftClipId, int cutUs) =>
      execute(RollEdit(leftClipId, cutUs), coalesceKey: ('roll', leftClipId));

  /// Inserts a still of the frame under the playhead into the selected clip.
  Future<void> freezeFrame() async {
    final clip = selectedClip;
    final asset = clip == null ? null : assetOf(clip);
    if (clip == null || asset == null || asset.kind != MediaKind.video) {
      _notices.add('Select a video clip under the playhead');
      return;
    }
    final at = playheadUs.value;
    if (!clip.containsTime(at)) {
      _notices.add('Move the playhead over the clip');
      return;
    }
    busy.value = true;
    try {
      final frame = await engine.extractFrame(asset.uri, clip.sourceTimeAt(at));
      final still = MediaAsset(
        id: newId('a'),
        uri: frame.uri,
        name: '${asset.name} frame',
        kind: MediaKind.image,
        width: frame.width,
        height: frame.height,
        hasVideo: true,
      );
      final freeze = InsertFreezeFrame(clip.id, at, still);
      execute(freeze, select: {freeze.freezeClipId});
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
    } finally {
      busy.value = false;
    }
  }

  /// Progress of a running reverse render (null when idle).
  final Signal<double?> reverseProgress = Signal(null);
  ExportJob? _reverseJob;

  /// Reverses the selected clip, or restores it if it was reversed before.
  Future<void> reverseSelected() async {
    final clip = selectedClip;
    final asset = clip == null ? null : assetOf(clip);
    if (clip == null || asset == null || asset.kind != MediaKind.video) {
      _notices.add('Select a video clip to reverse');
      return;
    }
    if (clip.reversedFrom != null) {
      execute(ReverseClip(clip.id, null));
      return;
    }
    if (_reverseJob != null) return;
    final rate = current.settings.frameRate.fps.round();
    try {
      final job = await engine.reverse(
        asset.uri,
        startUs: clip.sourceStartUs,
        endUs: clip.sourceEndUs,
        frameRate: rate,
      );
      _reverseJob = job;
      reverseProgress.value = 0;
      void onStatus() => reverseProgress.value = job.status.value.progress;
      job.status.addListener(onStatus);
      final result = await job.done;
      job.status.removeListener(onStatus);
      if (result.state != ExportState.completed || result.path == null) {
        if (result.state == ExportState.failed) _notices.add('Reverse failed: ${result.error ?? ''}');
        return;
      }
      final uri = mediaUriOfPath(result.path!);
      final probe = await engine.probe(uri);
      final reversed = probe.toAsset(id: newId('a'), uri: uri);
      final named = reversed.copyWith(name: '${asset.name} (reversed)');
      if (current.clipById(clip.id) != null) execute(ReverseClip(clip.id, named));
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
    } finally {
      _reverseJob = null;
      reverseProgress.value = null;
    }
  }

  Future<void> cancelReverse() async => _reverseJob?.cancel();

  // ---------------------------------------------------------------------------
  // Phase 2: text, stickers and audio
  // ---------------------------------------------------------------------------

  /// Adds a text clip at the playhead and selects it.
  String addText([TextContent content = const TextContent(text: 'Your text')]) {
    final add = AddGraphic.text(content, atUs: playheadUs.value);
    execute(add, select: {add.clipId});
    return add.clipId;
  }

  void updateText(TextContent content) => updateSelected(
    (c) => c.copyWith(text: content, name: content.text),
    label: 'Edit text',
    coalesceKey: ('text', selectedClip?.id),
  );

  void addSticker(StickerContent sticker) {
    final add = AddGraphic.sticker(sticker, atUs: playheadUs.value);
    execute(add, select: {add.clipId});
  }

  /// Adds a built-in sound (effect or music loop) at the playhead.
  Future<void> addSound(SoundItem item) async {
    busy.value = true;
    try {
      final uri = await service<SoundLibrary>().materialize(item);
      final probe = await engine.probe(uri);
      final asset = probe.toAsset(id: newId('a'), uri: uri).copyWith(name: item.name);
      addAssets([asset]);
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
    } finally {
      busy.value = false;
    }
  }

  /// Timeline position where the running voice-over started.
  final Signal<int?> recordingFrom = Signal(null);

  Future<bool> startVoiceOver() async {
    if (recordingFrom.value != null) return true;
    await pause();
    try {
      await engine.startRecording();
      recordingFrom.value = playheadUs.value;
      return true;
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
      return false;
    }
  }

  Future<void> stopVoiceOver({bool keep = true}) async {
    final from = recordingFrom.value;
    if (from == null) return;
    recordingFrom.value = null;
    if (!keep) {
      await engine.cancelRecording();
      return;
    }
    final result = await engine.stopRecording();
    if (result == null) return;
    try {
      final probe = await engine.probe(result.uri);
      final asset = probe.toAsset(id: newId('a'), uri: result.uri);
      final add = AddMedia([asset.copyWith(name: 'Voice-over')], atUs: from);
      execute(add, select: {add.clipIds.single});
    } on VideoEngineException catch (e) {
      _notices.add(e.message);
    }
  }

  Future<double> recordingLevel() => engine.recordingLevel();

  /// Ducks the selected clip's track under everything else that has sound.
  void autoDuckSelectedTrack() {
    final track = selectedTrack;
    if (track == null) return;
    if (execute(AutoDuck(track.id))) {
      _notices.add('Music lowered under other sound');
    } else {
      _notices.add('Nothing else plays sound over this track');
    }
  }

  /// Puts markers on the beats of the selected clip's audio.
  Future<void> markBeats() async {
    final clip = selectedClip;
    final asset = clip == null ? null : assetOf(clip);
    if (clip == null || asset == null || !asset.hasAudio) {
      _notices.add('Select a clip with sound');
      return;
    }
    busy.value = true;
    try {
      final peaks = await waveforms.get(asset);
      if (peaks == null) return;
      final beats = BeatDetector.detect(peaks, WaveformCache.peaksPerSecond);
      final times = [
        for (final b in beats)
          if (b >= clip.sourceStartUs && b < clip.sourceEndUs)
            clip.startUs + clip.timelineDurationFor(b - clip.sourceStartUs),
      ];
      if (times.isEmpty) {
        _notices.add('No clear beats found');
        return;
      }
      execute(AddMarkers(times, label: 'Mark beats', markerLabel: 'beat'));
      _notices.add('Marked ${times.length} beats');
    } finally {
      busy.value = false;
    }
  }

  void clearMarkers() => execute(const ClearMarkers());

  // ---------------------------------------------------------------------------
  // Persistence & lifetime
  // ---------------------------------------------------------------------------

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), () => unawaited(save()));
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await repository.save(current);
    } catch (e) {
      _notices.add('Could not save: $e');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await save();
    _disposed = true;
    _planTimer?.cancel();
    _panelTimer?.cancel();
    playheadUs.removeListener(_onPlayheadMoved);
    _ticker.dispose();
    proxies.enabled.removeListener(_onProxiesChanged);
    proxies.ready.removeListener(_onProxiesChanged);
    playing.removeListener(_onPlayingChanged);
    source.playing.removeListener(_onPlayingChanged);
    thumbnails.paused = false;
    final session = preview.value;
    session?.state.removeListener(_onPreviewState);
    preview.value = null;
    await session?.dispose();
    await source.dispose();
    await _notices.close();
  }
}

/// Places a ready-made clip on a track (used for solids).
class _PlaceClip extends EditCommand {
  const _PlaceClip(this.clip, this.trackId);

  final Clip clip;
  final String trackId;

  @override
  String get label => 'Add colour';

  @override
  Project apply(Project project) {
    final p = Placement.ensureMainTrack(project);
    final track = p.trackById(trackId) ?? p.mainTrack!;
    return p.updateTrack(track.id, (t) => Placement.place(t, clip));
  }
}

/// An on-device analysis in progress.
class AiTask {
  const AiTask(this.label, this.progress, this.cancel, {this.detail});

  final String label;
  final ValueListenable<double> progress;
  final Future<void> Function() cancel;

  /// What it is doing now, for long tasks (empty when nothing to add).
  final ValueListenable<String>? detail;
}
