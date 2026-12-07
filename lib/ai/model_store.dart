import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_storage/just_storage.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'model_catalog.dart';
import 'model_files_io.dart' if (dart.library.js_interop) 'model_files_web.dart' as files;

enum DownloadStage { waiting, downloading, verifying, unpacking, failed }

@immutable
class DownloadState {
  const DownloadState(this.stage, {this.done = 0, this.total = 0, this.error});

  final DownloadStage stage;
  final int done;
  final int total;
  final String? error;

  double get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : 0;

  bool get active => stage != DownloadStage.failed;
}

/// The models and runtimes on this device: downloads (one at a time, so
/// files shared by models are fetched once), licenses the user accepted,
/// and their Hugging Face token.
class ModelStore {
  ModelStore._(this._engine, this._storage, this._secure, this.root);

  static Future<ModelStore> open(VideoEngine engine) async {
    final root = files.supported ? await files.storageRoot() : '';
    final store = ModelStore._(engine, await JustStorage.standard(), await JustStorage.encrypted(), root);
    await store._load();
    return store;
  }

  final VideoEngine _engine;
  final JustStandardStorage _storage;
  final JustSecureStorage _secure;

  /// Folder holding everything downloaded.
  final String root;

  /// Whether this platform can keep models at all (not in browsers).
  bool get supported => files.supported;

  /// `windows`, `linux`, `macos`, `android`…
  String get platform => files.platformName;

  /// Bumps whenever files appear or go.
  final ValueNotifier<int> revision = ValueNotifier(0);

  /// Downloads queued, running or failed, by model or runtime id.
  final ValueNotifier<Map<String, DownloadState>> downloads = ValueNotifier(const {});

  /// Models whose licenses the user accepted.
  final ValueNotifier<Set<String>> accepted = ValueNotifier(const {});

  final ValueNotifier<bool> hasToken = ValueNotifier(false);

  /// Runtime to use when more than one is installed.
  final ValueNotifier<String?> preferredRuntime = ValueNotifier(null);

  Future<void> _load() async {
    try {
      accepted.value = {
        for (final e in jsonDecode(await _storage.read('aiAcceptedLicenses') ?? '[]') as List) e as String,
      };
    } on FormatException {
      accepted.value = const {};
    }
    preferredRuntime.value = await _storage.read('aiRuntime');
    hasToken.value = (await _secure.read('hfToken'))?.isNotEmpty ?? false;
    accepted.addListener(() => _storage.write('aiAcceptedLicenses', jsonEncode(accepted.value.toList())));
    preferredRuntime.addListener(() {
      final id = preferredRuntime.value;
      unawaited(id == null ? _storage.delete('aiRuntime') : _storage.write('aiRuntime', id));
      _support = null;
    });
  }

  // ---------------------------------------------------------------------------
  // Files
  // ---------------------------------------------------------------------------

  String _path(List<String> parts) => parts.fold(root, files.join);

  String pathOf(ModelFile f) => _path(['files', f.id, f.fileName]);

  bool isFileReady(ModelFile f) => files.isComplete(pathOf(f), f.bytes);

  bool isModelReady(VideoModel m) => supported && m.files.every(isFileReady);

  List<VideoModel> get readyModels => [
    for (final m in ModelCatalog.models)
      if (isModelReady(m)) m,
  ];

  /// Bytes still to download for [list] (partial downloads count as done).
  int missingBytes(Iterable<ModelFile> list) => list
      .where((f) => !isFileReady(f))
      .fold(0, (s, f) => s + f.bytes - files.partialBytes(pathOf(f)).clamp(0, f.bytes));

  // ---------------------------------------------------------------------------
  // Runtimes
  // ---------------------------------------------------------------------------

  List<GenerationRuntime> get runtimes => ModelCatalog.runtimesFor(platform);

  String _runtimeFolder(GenerationRuntime r) => _path(['runtimes', r.id]);

  /// The folder with the runtime's libraries, once unpacked.
  String? runtimeLibraryDir(GenerationRuntime r) => files.readText(files.join(_runtimeFolder(r), '.ready'));

  bool isRuntimeReady(GenerationRuntime r) => supported && runtimeLibraryDir(r) != null;

  /// The runtime generation uses: the preferred one if installed, else the
  /// NVIDIA one, else any.
  GenerationRuntime? get activeRuntime {
    final ready = runtimes.where(isRuntimeReady).toList();
    if (ready.isEmpty) return null;
    return ready.where((r) => r.id == preferredRuntime.value).firstOrNull ??
        ready.where((r) => r.nvidiaOnly).firstOrNull ??
        ready.first;
  }

  // ---------------------------------------------------------------------------
  // Device check
  // ---------------------------------------------------------------------------

  Future<GenerationSupport>? _support;

  /// What the device offers, with the active runtime; cached until the
  /// runtime changes or [refresh].
  Future<GenerationSupport> support({bool refresh = false}) {
    if (refresh) _support = null;
    return _support ??= () async {
      final runtime = activeRuntime;
      return _engine.generationSupport(
        runtimeDirectory: runtime == null ? null : runtimeLibraryDir(runtime),
        storageDirectory: supported ? root : null,
      );
    }();
  }

  // ---------------------------------------------------------------------------
  // Licenses and token
  // ---------------------------------------------------------------------------

  void accept(VideoModel m) => accepted.value = {...accepted.value, m.id};

  Future<String?> token() => _secure.read('hfToken');

  Future<void> setToken(String? token) async {
    final t = token?.trim() ?? '';
    if (t.isEmpty) {
      await _secure.delete('hfToken');
    } else {
      await _secure.write('hfToken', t);
    }
    hasToken.value = t.isNotEmpty;
  }

  // ---------------------------------------------------------------------------
  // Downloads
  // ---------------------------------------------------------------------------

  final Queue<_Job> _queue = Queue();
  _Job? _running;

  void _set(String id, DownloadState? state) {
    final next = {...downloads.value};
    if (state == null) {
      next.remove(id);
    } else {
      next[id] = state;
    }
    downloads.value = next;
  }

  /// Downloads [m]'s missing files. The license must be accepted first.
  void downloadModel(VideoModel m) {
    if (!accepted.value.contains(m.id)) throw StateError('License of ${m.name} not accepted');
    _enqueue(_Job(m.id, m.files));
  }

  /// Downloads and unpacks [r].
  void downloadRuntime(GenerationRuntime r) => _enqueue(_Job(r.id, r.files, runtime: r));

  void _enqueue(_Job job) {
    if (!supported) return;
    if (_running?.id == job.id || _queue.any((j) => j.id == job.id)) return;
    _queue.add(job);
    _set(job.id, DownloadState(DownloadStage.waiting, total: _total(job)));
    unawaited(_pump());
  }

  /// The size of the files [job] still fetches (files other models brought
  /// along already are not counted).
  int _total(_Job job) => job.items.where((f) => !isFileReady(f)).fold(0, (s, f) => s + f.bytes);

  /// Stops [id]'s download (a partial file stays, so it resumes later).
  void cancel(String id) {
    _queue.removeWhere((j) => j.id == id);
    final running = _running;
    if (running?.id == id) running!.handle.cancel();
    _set(id, null);
  }

  /// Forgets a failed download's message.
  void dismiss(String id) {
    if (downloads.value[id]?.stage == DownloadStage.failed) _set(id, null);
  }

  Future<void> _pump() async {
    if (_running != null) return;
    while (_queue.isNotEmpty) {
      final job = _running = _queue.removeFirst();
      try {
        await _run(job);
        _set(job.id, null);
      } on files.DownloadCancelled {
        _set(job.id, null);
      } on Object catch (e) {
        if (job.handle.cancelled) {
          _set(job.id, null);
        } else {
          _set(job.id, DownloadState(DownloadStage.failed, error: e is VideoEngineException ? e.message : '$e'));
        }
      } finally {
        _running = null;
        revision.value++;
      }
    }
  }

  Future<void> _run(_Job job) async {
    final total = _total(job);
    final missing = missingBytes(job.items);
    final free = (await support()).freeDiskBytes;
    // Runtimes unpack next to their archives for a moment.
    final need = missing + (job.runtime == null ? 0 : total * 3) + (512 << 20);
    if (free != null && free < need) {
      throw VideoEngineException('Needs ${_gbText(need)} of free space; ${_gbText(free)} free');
    }
    final token = await this.token();
    var before = 0;
    for (final f in job.items) {
      if (job.handle.cancelled) throw const files.DownloadCancelled();
      if (isFileReady(f)) continue;
      final base = before;
      var last = DateTime.now();
      await files.download(
        url: f.url,
        path: pathOf(f),
        size: f.bytes,
        sha256Hex: f.sha256,
        handle: job.handle,
        token: f.fromHuggingFace ? token : null,
        onBytes: (bytes) {
          final now = DateTime.now();
          if (bytes < f.bytes && now.difference(last) < const Duration(milliseconds: 150)) return;
          last = now;
          _set(
            job.id,
            DownloadState(
              bytes >= f.bytes ? DownloadStage.verifying : DownloadStage.downloading,
              done: base + bytes,
              total: total,
            ),
          );
        },
      );
      before += f.bytes;
      revision.value++;
    }
    final runtime = job.runtime;
    if (runtime != null) {
      _set(job.id, DownloadState(DownloadStage.unpacking, done: total, total: total));
      final folder = _runtimeFolder(runtime);
      await files.deletePath(folder);
      for (final f in runtime.files) {
        await files.unzip(pathOf(f), folder);
      }
      final lib = files.findRuntimeLibrary(folder);
      if (lib == null) throw const VideoEngineException('The runtime archive has no generation library');
      await files.writeText(files.join(folder, '.ready'), lib);
      // The archives are not needed once unpacked.
      for (final f in runtime.files) {
        await files.deletePath(files.join(root, files.join('files', f.id)));
      }
      _support = null;
    }
  }

  static String _gbText(int bytes) => '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';

  /// Removes [m]'s files that no other installed or downloading model uses.
  Future<void> deleteModel(VideoModel m) async {
    cancel(m.id);
    final keep = <String>{
      for (final other in ModelCatalog.models)
        if (other.id != m.id && (isModelReady(other) || downloads.value.containsKey(other.id)))
          for (final f in other.files) f.id,
    };
    for (final f in m.files) {
      if (!keep.contains(f.id)) await files.deletePath(_path(['files', f.id]));
    }
    revision.value++;
  }

  Future<void> deleteRuntime(GenerationRuntime r) async {
    cancel(r.id);
    await files.deletePath(_runtimeFolder(r));
    for (final f in r.files) {
      await files.deletePath(_path(['files', f.id]));
    }
    _support = null;
    revision.value++;
  }

  // ---------------------------------------------------------------------------
  // Generation
  // ---------------------------------------------------------------------------

  /// The request for [model] with the user's choices; null when the model
  /// or runtime is missing.
  Future<VideoGenerationRequest?> request(
    VideoModel model, {
    required String prompt,
    required VideoQuality quality,
    required VideoShape shape,
    required double seconds,
    String? startImageUri,
    bool fullDecoder = false,
  }) async {
    final runtime = activeRuntime;
    final runtimeDir = runtime == null ? null : runtimeLibraryDir(runtime);
    if (runtimeDir == null || !isModelReady(model)) return null;
    final support = await this.support();
    final q = model.sizes.containsKey(quality) ? quality : model.qualities.last;
    final (width, height) = model.sizes[q]![shape]!;
    String? path(ModelFile? f) => f == null ? null : pathOf(f);
    final tiny = fullDecoder ? null : model.tinyVae;
    return VideoGenerationRequest(
      runtimeDirectory: runtimeDir,
      diffusionModel: pathOf(model.diffusion),
      textEncoder: path(model.textEncoder),
      llm: path(model.llm),
      connectors: path(model.connectors),
      vae: path(model.vae),
      tinyVae: path(tiny),
      audioVae: path(model.audioVae),
      prompt: prompt,
      negativePrompt: model.negativePrompt,
      width: width,
      height: height,
      frames: model.framesFor(seconds),
      fps: model.fps,
      steps: model.steps[q]!,
      cfgScale: model.cfgScale,
      flowShift: model.flowShift,
      startImageUri: startImageUri,
      device: support.bestGpu?.name,
    );
  }
}

class _Job {
  _Job(this.id, this.items, {this.runtime});

  final String id;
  final List<ModelFile> items;
  final GenerationRuntime? runtime;
  final handle = files.DownloadHandle();
}
