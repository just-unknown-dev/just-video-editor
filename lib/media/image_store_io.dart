import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'image_store.dart';

Future<ImageStore> openImageStore() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}graphics');
  await dir.create(recursive: true);
  return _FileImageStore(dir);
}

class _FileImageStore implements ImageStore {
  _FileImageStore(this._dir);

  final Directory _dir;

  File _file(String key) => File('${_dir.path}${Platform.pathSeparator}${ImageStore.fileNameFor(key)}');

  @override
  Future<RenderedImage?> lookup(String key) async {
    final file = _file(key);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final (w, h) = await ImageStore.pngSize(bytes);
    return RenderedImage(uri: file.uri.toString(), width: w, height: h);
  }

  @override
  Future<RenderedImage?> save(String key, Uint8List png) async {
    final file = _file(key);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(png, flush: true);
    await tmp.rename(file.path);
    final (w, h) = await ImageStore.pngSize(png);
    return RenderedImage(uri: file.uri.toString(), width: w, height: h);
  }
}
