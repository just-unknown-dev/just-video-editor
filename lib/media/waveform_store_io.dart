import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'waveform_store.dart';

Future<WaveformStore> openWaveformStore() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}${Platform.pathSeparator}waveforms');
  await dir.create(recursive: true);
  return _FileWaveformStore(dir);
}

/// One small file of peaks per media file version.
class _FileWaveformStore implements WaveformStore {
  _FileWaveformStore(this._dir);

  final Directory _dir;

  File _file(String key) => File('${_dir.path}${Platform.pathSeparator}${WaveformStore.fileNameFor(key)}');

  @override
  Future<Uint8List?> read(String key) async {
    final file = _file(key);
    return await file.exists() ? file.readAsBytes() : null;
  }

  /// Atomic: writes a temp file, then renames it into place.
  @override
  Future<void> write(String key, Uint8List peaks) async {
    final file = _file(key);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(peaks, flush: true);
    await tmp.rename(file.path);
  }
}
