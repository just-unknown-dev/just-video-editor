import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';

import 'project_bundles_io.dart' if (dart.library.js_interop) 'project_bundles_web.dart' as impl;

/// An imported bundle: a new project (or template) with its files in place.
typedef ImportedBundle = ({Project project, bool template, List<String> missing});

/// Writes and reads `.jvp` bundles on this platform.
class ProjectBundles {
  ProjectBundles(this._engine);

  final VideoEngine _engine;

  static const mimeType = 'application/zip';

  /// Writes [project] (with its media) to a bundle file in the cache and
  /// returns its path.
  Future<String> export(Project project, {bool template = false, void Function(double progress)? onProgress}) =>
      impl.exportBundle(_engine, project, template: template, onProgress: onProgress);

  /// Unpacks the bundle at local [uri]; media goes into app storage.
  Future<ImportedBundle> import(String uri, {void Function(double progress)? onProgress}) =>
      impl.importBundle(uri, onProgress: onProgress);

  /// Lets the user pick a `.jvp` file; returns its local URI (null if cancelled).
  Future<String?> pick() async =>
      (await _engine.importFile(directory: 'imports', extensions: [ProjectBundle.fileExtension]))?.uri;

  Future<void> share(String path, String name) => _engine.shareFile(path, mimeType: mimeType, title: name);

  /// Saved as a generic binary so the system keeps the `.jvp` name.
  Future<String> saveToDownloads(String path, String name) => _engine.saveToDownloads(
    path,
    displayName: '$name.${ProjectBundle.fileExtension}',
    mimeType: 'application/octet-stream',
  );

  /// Deletes media unpacked from bundles that none of [inUse] points into.
  Future<void> cleanUp(Set<String> inUse) => impl.cleanUp(inUse);

  /// Removes a bundle file this app wrote or imported.
  Future<void> discard(String pathOrUri) => impl.discard(pathOrUri);
}
