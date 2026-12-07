import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:just_video_engine/just_video_engine.dart';
import 'package:path_provider/path_provider.dart';

const supported = true;

final _sep = Platform.pathSeparator;

String join(String a, String b) => '$a$_sep$b';

/// Where models and runtimes are kept (not backed up, not in projects).
Future<String> storageRoot() async {
  final dir = Directory(join((await getApplicationSupportDirectory()).path, 'ai_models'));
  await dir.create(recursive: true);
  return dir.path;
}

/// Whether [path] is a complete file of [size] bytes.
bool isComplete(String path, int size) {
  final f = File(path);
  return f.existsSync() && f.lengthSync() == size;
}

bool exists(String path) => File(path).existsSync() || Directory(path).existsSync();

Future<void> deletePath(String path) async {
  for (final p in [path, '$path.part']) {
    final type = FileSystemEntity.typeSync(p);
    if (type == FileSystemEntityType.directory) {
      await Directory(p).delete(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      await File(p).delete();
    }
  }
}

Future<void> writeText(String path, String text) async {
  await File(path).parent.create(recursive: true);
  await File(path).writeAsString(text);
}

String? readText(String path) {
  final f = File(path);
  return f.existsSync() ? f.readAsStringSync() : null;
}

/// Unpacks the ZIP [archive] into [directory] (streaming: entries can be
/// larger than memory). Refuses entries that would land outside it.
Future<void> unzip(String archive, String directory) =>
    Isolate.run(() => _unzip(archive, directory), debugName: 'jve-unzip');

Future<void> _unzip(String archive, String directory) async {
  final root = Directory(directory)..createSync(recursive: true);
  final rootPath = root.absolute.path;
  final file = await File(archive).open();
  try {
    final reader = await ZipReader.open(_FileInput(file, await file.length()));
    for (final e in reader.entries) {
      final relative = e.name.replaceAll('\\', '/');
      if (relative.split('/').contains('..') || relative.startsWith('/')) {
        throw FormatException('Unsafe path in archive: ${e.name}');
      }
      final target = '$rootPath$_sep${relative.split('/').join(_sep)}';
      if (e.isDirectory) {
        Directory(target).createSync(recursive: true);
        continue;
      }
      File(target).parent.createSync(recursive: true);
      // Data starts after the local header and its name and extra fields.
      final header = ByteData.sublistView(await _read(file, e.localHeaderOffset, 30));
      if (header.getUint32(0, Endian.little) != 0x04034b50) throw FormatException('Damaged archive at ${e.name}');
      final start =
          e.localHeaderOffset + 30 + header.getUint16(26, Endian.little) + header.getUint16(28, Endian.little);
      final out = File(target).openWrite();
      try {
        final raw = _chunks(file, start, e.compressedSize);
        switch (e.method) {
          case 0:
            await out.addStream(raw);
          case 8:
            await out.addStream(raw.transform(ZLibDecoder(raw: true)));
          default:
            throw FormatException('Unsupported compression in ${e.name}');
        }
      } finally {
        await out.close();
      }
      if (File(target).lengthSync() != e.size) throw FormatException('Damaged archive at ${e.name}');
    }
  } finally {
    await file.close();
  }
}

Future<Uint8List> _read(RandomAccessFile file, int offset, int length) async {
  await file.setPosition(offset);
  return file.read(length);
}

Stream<List<int>> _chunks(RandomAccessFile file, int start, int length) async* {
  for (var done = 0; done < length;) {
    final n = length - done < (4 << 20) ? length - done : (4 << 20);
    yield await _read(file, start + done, n);
    done += n;
  }
}

class _FileInput implements ZipInput {
  _FileInput(this._file, this.length);

  final RandomAccessFile _file;

  @override
  final int length;

  @override
  Future<Uint8List> read(int offset, int length) => _read(_file, offset, length);
}

/// The folder under [directory] that holds the runtime library.
String? findRuntimeLibrary(String directory) {
  final name = Platform.isWindows
      ? 'stable-diffusion.dll'
      : Platform.isMacOS
      ? 'libstable-diffusion.dylib'
      : 'libstable-diffusion.so';
  final dir = Directory(directory);
  if (!dir.existsSync()) return null;
  for (final e in dir.listSync(recursive: true)) {
    if (e is File && e.uri.pathSegments.last == name) return e.parent.path;
  }
  return null;
}

/// The platform name used in the catalog.
String get platformName => Platform.isWindows
    ? 'windows'
    : Platform.isMacOS
    ? 'macos'
    : Platform.isLinux
    ? 'linux'
    : Platform.operatingSystem;
