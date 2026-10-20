import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'document_store.dart';

Future<DocumentStore> openDocumentStore() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}projects');
  await dir.create(recursive: true);
  return _FileDocumentStore(dir);
}

class _FileDocumentStore implements DocumentStore {
  _FileDocumentStore(this._dir);

  final Directory _dir;

  File _file(String id) => File('${_dir.path}${Platform.pathSeparator}$id.jvproj');

  @override
  Future<String?> read(String id) async {
    final file = _file(id);
    return await file.exists() ? file.readAsString() : null;
  }

  /// Atomic: writes a temp file, then renames over the old one.
  @override
  Future<void> write(String id, String contents) async {
    final file = _file(id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(contents, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> delete(String id) async {
    final file = _file(id);
    if (await file.exists()) await file.delete();
  }
}
