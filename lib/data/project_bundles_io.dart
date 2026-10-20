import 'dart:io';
import 'dart:typed_data';

import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:path_provider/path_provider.dart';

import 'project_bundles.dart';

Future<String> exportBundle(
  VideoEngine engine,
  Project project, {
  required bool template,
  void Function(double progress)? onProgress,
}) async {
  final work = Directory('${(await getTemporaryDirectory()).path}/jve_bundles');
  await work.create(recursive: true);
  // Bundles handed to the share sheet stay until the next export.
  await for (final old in work.list()) {
    if (old is File) await old.delete();
  }
  final safe = project.name.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_').trim();
  final file = File('${work.path}/${safe.isEmpty ? 'project' : safe}.${ProjectBundle.fileExtension}');
  final sizes = {for (final a in project.assets.values) a.uri: a.sizeBytes};
  var copies = 0;
  final raf = await file.open(mode: FileMode.write);
  try {
    await ProjectBundle.write(
      project,
      _FileOutput(raf),
      template: template,
      onProgress: onProgress,
      source: (uri) async {
        final local = _localFile(uri);
        if (local != null) {
          return await local.exists() ? BundleSource(length: await local.length(), open: local.openRead) : null;
        }
        if (!uri.startsWith('content:')) return null;
        // Content URIs are copied next to the bundle one at a time, while
        // that entry is written.
        final temp = File('${work.path}/source_${copies++}');
        final known = sizes[uri] ?? 0;
        return BundleSource(
          length: known > 0 ? known : null,
          open: () async* {
            try {
              await engine.copyToFile(uri, temp.path);
              yield* temp.openRead();
            } finally {
              if (await temp.exists()) await temp.delete();
            }
          },
        );
      },
    );
  } catch (_) {
    await raf.close();
    if (await file.exists()) await file.delete();
    rethrow;
  }
  await raf.close();
  return file.path;
}

Future<ImportedBundle> importBundle(String uri, {void Function(double progress)? onProgress}) async {
  final source = File(Uri.parse(uri).toFilePath());
  final raf = await source.open();
  try {
    final contents = await ProjectBundle.read(_FileInput(raf, await raf.length()));
    final template = contents.manifest.isTemplate;
    final id = newId(template ? 't' : 'p');
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/jve_media/bundles/$id');
    final project = await contents.unpack(
      projectId: id,
      onProgress: onProgress,
      store: (entry, data, size) async {
        // Only the last path segment, so a bundle cannot write elsewhere.
        var name = entry.split('/').last.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
        if (name.isEmpty || name.startsWith('.')) name = 'file$name';
        final target = File('${dir.path}/$name');
        await target.parent.create(recursive: true);
        final sink = target.openWrite();
        try {
          await sink.addStream(data);
        } finally {
          await sink.close();
        }
        return Uri.file(target.path).toString();
      },
    );
    return (project: project, template: template, missing: contents.manifest.missing);
  } finally {
    await raf.close();
  }
}

Future<void> cleanUp(Set<String> inUse) async {
  final root = Directory('${(await getApplicationSupportDirectory()).path}/jve_media/bundles');
  if (!await root.exists()) return;
  await for (final dir in root.list()) {
    if (dir is! Directory) continue;
    final prefix = Uri.directory(dir.path).toString();
    if (!inUse.any((uri) => uri.startsWith(prefix))) await dir.delete(recursive: true);
  }
}

Future<void> discard(String pathOrUri) async {
  final file = File(pathOrUri.startsWith('file:') ? Uri.parse(pathOrUri).toFilePath() : pathOrUri);
  if (await file.exists()) await file.delete();
}

File? _localFile(String uri) {
  if (uri.startsWith('file:')) return File(Uri.parse(uri).toFilePath());
  if (uri.startsWith('/')) return File(uri);
  if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(uri)) return File(uri);
  return null;
}

class _FileOutput implements ZipOutput {
  _FileOutput(this._file);

  final RandomAccessFile _file;

  @override
  Future<void> add(List<int> bytes) => _file.writeFrom(bytes);
}

class _FileInput implements ZipInput {
  _FileInput(this._file, this.length);

  final RandomAccessFile _file;

  @override
  final int length;

  @override
  Future<Uint8List> read(int offset, int length) async {
    await _file.setPosition(offset);
    return _file.read(length);
  }
}
