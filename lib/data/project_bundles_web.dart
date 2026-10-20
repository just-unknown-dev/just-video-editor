import 'dart:typed_data';

import 'package:just_video_core/just_video_core.dart';
import 'package:just_video_engine/just_video_engine.dart';
import 'package:just_video_engine/web_files.dart';
import 'package:web/web.dart' as web;

import 'project_bundles.dart';

/// Bundles being handed to the browser's downloads.
const _bundles = 'jve_bundles';

/// Media unpacked from bundles, a folder per project.
const _unpacked = 'jve_media/bundles';

Future<String> exportBundle(
  VideoEngine engine,
  Project project, {
  required bool template,
  void Function(double progress)? onProgress,
}) async {
  // Bundles stay until the next export (the download reads them first).
  await WebFiles.deleteFolder(_bundles);
  final safe = project.name.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '_').trim();
  final writer = await WebFiles.create(
    _bundles,
    '${safe.isEmpty ? 'project' : safe}.${ProjectBundle.fileExtension}',
    replace: true,
  );
  try {
    await ProjectBundle.write(
      project,
      _WriterOutput(writer),
      template: template,
      onProgress: onProgress,
      source: (uri) async {
        try {
          final blob = await WebFiles.blob(uri);
          return BundleSource(length: blob.size, open: () => WebFiles.stream(blob));
        } on Object {
          return null;
        }
      },
    );
    return await writer.close();
  } catch (_) {
    await writer.abort();
    rethrow;
  }
}

Future<ImportedBundle> importBundle(String uri, {void Function(double progress)? onProgress}) async {
  final contents = await ProjectBundle.read(_BlobInput(await WebFiles.blob(uri)));
  final template = contents.manifest.isTemplate;
  final id = newId(template ? 't' : 'p');
  final project = await contents.unpack(
    projectId: id,
    onProgress: onProgress,
    store: (entry, data, size) async {
      // Only the last path segment, so a bundle cannot write elsewhere.
      var name = entry.split('/').last.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
      if (name.isEmpty || name.startsWith('.')) name = 'file$name';
      final writer = await WebFiles.create('$_unpacked/$id', name, replace: true);
      try {
        await for (final chunk in data) {
          await writer.add(chunk);
        }
        return await writer.close();
      } catch (_) {
        await writer.abort();
        rethrow;
      }
    },
  );
  return (project: project, template: template, missing: contents.manifest.missing);
}

Future<void> cleanUp(Set<String> inUse) async {
  for (final id in await WebFiles.list(_unpacked)) {
    final prefixes = ['opfs:$_unpacked/$id/', 'mem:$_unpacked/$id/'];
    if (!inUse.any((uri) => prefixes.any(uri.startsWith))) await WebFiles.deleteFolder('$_unpacked/$id');
  }
}

/// Bundles handed to downloads stay until the next export clears them: the
/// browser may still be reading the file.
Future<void> discard(String pathOrUri) async {
  if (pathOrUri.startsWith('opfs:$_bundles/') || pathOrUri.startsWith('mem:$_bundles/')) return;
  await WebFiles.delete(pathOrUri);
}

class _WriterOutput implements ZipOutput {
  _WriterOutput(this._writer);

  final WebFileWriter _writer;

  @override
  Future<void> add(List<int> bytes) => _writer.add(bytes);
}

class _BlobInput implements ZipInput {
  _BlobInput(this._blob);

  final web.Blob _blob;

  @override
  int get length => _blob.size;

  @override
  Future<Uint8List> read(int offset, int length) => WebFiles.readRange(_blob, offset, length);
}
