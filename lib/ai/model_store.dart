import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_downloader/just_downloader.dart'
    show
        Checksum,
        DownloadErrorKind,
        DownloadManager,
        DownloadRequest,
        DownloadStatus,
        DownloadTask,
        DownloaderSettings;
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

/// The models and runtimes on this device: downloads (through
/// just_downloader, so they resume, and on Android go on in the background;
/// a file several models share is fetched once), licenses the user accepted,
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
    // Downloads that were under way when the app last closed carry on.
    try {
      for (final id in jsonDecode(await _storage.read('aiDownloads') ?? '[]') as List) {
        final job = _jobFor(id as String);
        if (job != null) _start(job);
      }
    } on FormatException {
      // Nothing to carry on.
    }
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
      .fold(0, (s, f) => s + f.bytes - (_manager?[_taskId(f)]?.receivedBytes ?? 0).clamp(0, f.bytes));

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
    final m = _manager;
    if (m != null) {
      if (t.isEmpty) {
        await m.clearCredentials(_hfHost);
      } else {
        await m.setCredentials(_hfHost, {'Authorization': 'Bearer $t'});
      }
    }
    // Downloads that stopped for want of a token start again.
    if (t.isNotEmpty) {
      for (final id in _authFailed.toList()) {
        final job = _jobFor(id);
        if (job != null) _start(job);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Downloads
  // ---------------------------------------------------------------------------

  /// The token goes to Hugging Face alone, never to the hosts it redirects to.
  static const _hfHost = 'huggingface.co';

  /// Model and runtime downloads under way, by id.
  final _jobs = <String, _Job>{};

  /// Jobs that failed for want of a (valid) Hugging Face token.
  final _authFailed = <String>{};

  DownloadManager? _manager;
  Future<DownloadManager>? _opening;

  static String _taskId(ModelFile f) => 'ai-file:${f.id}';

  /// The download manager, opened on first use (on Android it runs in a
  /// service, so it is not started unless something downloads).
  Future<DownloadManager> _downloads() => _opening ??= () async {
    try {
      final m = await DownloadManager.open(settings: const DownloaderSettings(userAgent: 'JustVideoEditor'));
      final token = await this.token();
      if (token != null && token.isNotEmpty) await m.setCredentials(_hfHost, {'Authorization': 'Bearer $token'});
      // The store lives as long as the app.
      m.updates.listen(_onTask);
      return _manager = m;
    } on Object {
      _opening = null;
      rethrow;
    }
  }();

  void _set(String id, DownloadState? state) {
    final next = {...downloads.value};
    if (state == null) {
      next.remove(id);
    } else {
      next[id] = state;
    }
    downloads.value = next;
  }

  _Job? _jobFor(String id) {
    for (final m in ModelCatalog.models) {
      if (m.id == id) return _Job(m.id, m.files);
    }
    for (final r in runtimes) {
      if (r.id == id) return _Job(r.id, r.files, runtime: r);
    }
    return null;
  }

  void _saveJobs() => unawaited(_storage.write('aiDownloads', jsonEncode(_jobs.keys.toList())));

  /// Downloads [m]'s missing files. The license must be accepted first.
  void downloadModel(VideoModel m) {
    if (!accepted.value.contains(m.id)) throw StateError('License of ${m.name} not accepted');
    _start(_Job(m.id, m.files));
  }

  /// Downloads and unpacks [r].
  void downloadRuntime(GenerationRuntime r) => _start(_Job(r.id, r.files, runtime: r));

  void _start(_Job job) {
    if (!supported || _jobs.containsKey(job.id)) return;
    _authFailed.remove(job.id);
    // Files other models brought along already are not counted.
    job.pending = [
      for (final f in job.items)
        if (!isFileReady(f)) f,
    ];
    job.total = job.pending.fold(0, (s, f) => s + f.bytes);
    _jobs[job.id] = job;
    _saveJobs();
    _set(job.id, DownloadState(DownloadStage.waiting, total: job.total));
    unawaited(_begin(job));
  }

  Future<void> _begin(_Job job) async {
    try {
      final m = await _downloads();
      if (job.cancelled) return;
      final free = (await support()).freeDiskBytes;
      // Runtimes unpack next to their archives for a moment.
      final need = missingBytes(job.items) + (job.runtime == null ? 0 : job.total * 3) + (512 << 20);
      if (free != null && free < need) {
        throw VideoEngineException('Needs ${_gbText(need)} of free space; ${_gbText(free)} free');
      }
      for (final f in job.pending) {
        if (job.cancelled) return;
        if (isFileReady(f)) continue;
        final task = m[_taskId(f)];
        if (task == null || task.status == DownloadStatus.completed) {
          await m.enqueue(_request(f));
        } else if (task.status.canResume) {
          await m.resume(task.id);
        } else if (task.status.canRetry) {
          await m.retry(task.id);
        }
      }
      job.started = true;
      _refresh();
    } on Object catch (e) {
      _fail(job, e is VideoEngineException ? e.message : '$e');
    }
  }

  DownloadRequest _request(ModelFile f) => DownloadRequest(
    id: _taskId(f),
    url: f.url,
    destination: pathOf(f),
    size: f.bytes,
    checksum: Checksum.sha256(f.sha256),
    title: f.fileName,
    metadata: const {'owner': 'ai-models'},
  );

  void _onTask(DownloadTask task) {
    if (!task.id.startsWith('ai-file:')) return;
    if (task.status == DownloadStatus.completed) revision.value++;
    _refresh();
  }

  /// Each job's state, from its files' downloads.
  void _refresh() {
    final m = _manager;
    for (final job in _jobs.values.toList()) {
      // Until its files are queued, their old states (a failure being
      // retried) say nothing about it.
      if (!job.started || job.finishing) continue;
      var done = 0;
      var stage = DownloadStage.waiting;
      var ready = true;
      (String, bool)? failure;
      for (final f in job.pending) {
        if (isFileReady(f)) {
          done += f.bytes;
          continue;
        }
        ready = false;
        final task = m?[_taskId(f)];
        if (task == null) continue;
        done += task.receivedBytes.clamp(0, f.bytes);
        switch (task.status) {
          case DownloadStatus.failed || DownloadStatus.cancelled:
            failure ??= _failure(task);
          case DownloadStatus.running || DownloadStatus.retrying:
            stage = DownloadStage.downloading;
          case DownloadStatus.verifying when stage == DownloadStage.waiting:
            stage = DownloadStage.verifying;
          default:
            break;
        }
      }
      if (failure != null) {
        _fail(job, failure.$1, auth: failure.$2);
      } else if (ready) {
        unawaited(_finish(job));
      } else {
        _set(job.id, DownloadState(stage, done: done, total: job.total));
      }
    }
  }

  /// What to tell the user about a failed file, and whether a token would help.
  (String, bool) _failure(DownloadTask task) {
    final e = task.error;
    if (e == null) return ('The download stopped', false);
    return switch (e.kind) {
      DownloadErrorKind.authRequired => (
        hasToken.value
            ? 'Hugging Face refused the download: accept the model\'s terms on its page, or check your token'
            : 'This file needs a Hugging Face account: add your access token and accept the model\'s terms on its page',
        true,
      ),
      DownloadErrorKind.checksumMismatch => ('The download was damaged (checksum mismatch); try again', false),
      DownloadErrorKind.insufficientSpace || DownloadErrorKind.fileSystem => (e.message, false),
      _ => ('Download failed: ${e.message}. It resumes where it stopped when you try again.', false),
    };
  }

  /// All of [job]'s files are here: unpack a runtime, then forget the job.
  Future<void> _finish(_Job job) async {
    if (job.finishing || job.cancelled) return;
    job.finishing = true;
    try {
      final runtime = job.runtime;
      if (runtime != null) {
        _set(job.id, DownloadState(DownloadStage.unpacking, done: job.total, total: job.total));
        await _unpackRuntime(runtime);
      }
      if (_jobs[job.id] == job) {
        _jobs.remove(job.id);
        _saveJobs();
        _set(job.id, null);
      }
    } on Object catch (e) {
      _fail(job, e is VideoEngineException ? e.message : '$e');
    } finally {
      revision.value++;
    }
    // The finished downloads need not stay in the downloader's list.
    final m = _manager;
    final needed = _neededFiles();
    for (final f in job.items) {
      if (!needed.contains(f.id) && m?[_taskId(f)]?.status == DownloadStatus.completed) {
        await m!.remove(_taskId(f));
      }
    }
  }

  Future<void> _unpackRuntime(GenerationRuntime runtime) async {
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

  void _fail(_Job job, String message, {bool auth = false}) {
    if (job.cancelled || _jobs[job.id] != job) return;
    _jobs.remove(job.id);
    _saveJobs();
    if (auth) _authFailed.add(job.id);
    _set(job.id, DownloadState(DownloadStage.failed, error: message));
    // The rest of its files wait for a retry.
    _pauseUnneeded(job);
  }

  /// Files that downloads still under way need.
  Set<String> _neededFiles() => {
    for (final j in _jobs.values)
      for (final f in j.items) f.id,
  };

  void _pauseUnneeded(_Job job) {
    final m = _manager;
    if (m == null) return;
    final needed = _neededFiles();
    for (final f in job.items) {
      if (!needed.contains(f.id)) unawaited(m.pause(_taskId(f)));
    }
  }

  /// Stops [id]'s download (partial files stay, so it resumes later).
  void cancel(String id) {
    _authFailed.remove(id);
    final job = _jobs.remove(id);
    _set(id, null);
    if (job == null) return;
    job.cancelled = true;
    _saveJobs();
    _pauseUnneeded(job);
  }

  /// Forgets a failed download's message.
  void dismiss(String id) {
    if (downloads.value[id]?.stage == DownloadStage.failed) {
      _authFailed.remove(id);
      _set(id, null);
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
      if (keep.contains(f.id)) continue;
      await _manager?.remove(_taskId(f));
      await files.deletePath(_path(['files', f.id]));
    }
    revision.value++;
  }

  Future<void> deleteRuntime(GenerationRuntime r) async {
    cancel(r.id);
    await files.deletePath(_runtimeFolder(r));
    for (final f in r.files) {
      await _manager?.remove(_taskId(f));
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

  /// The files that were missing when it started, and their size.
  List<ModelFile> pending = const [];
  int total = 0;

  bool started = false;
  bool finishing = false;
  bool cancelled = false;
}
