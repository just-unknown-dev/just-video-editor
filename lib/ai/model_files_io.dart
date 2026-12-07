import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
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

/// Bytes of [path].part already downloaded.
int partialBytes(String path) {
  final f = File('$path.part');
  return f.existsSync() ? f.lengthSync() : 0;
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

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// Stops a download; the partial file stays for resuming.
class DownloadHandle {
  HttpClient? _client;
  bool cancelled = false;

  void cancel() {
    cancelled = true;
    _client?.close(force: true);
  }
}

/// Downloads [url] to [path], resuming a partial download, then checks its
/// SHA-256. [onBytes] gets the bytes of this file so far. The Hugging Face
/// [token] is sent to huggingface.co alone, never to the hosts it redirects
/// to.
Future<void> download({
  required String url,
  required String path,
  required int size,
  required String sha256Hex,
  required DownloadHandle handle,
  required void Function(int bytes) onBytes,
  String? token,
}) async {
  final part = File('$path.part');
  await part.parent.create(recursive: true);
  var have = part.existsSync() ? part.lengthSync() : 0;
  if (have > size) {
    await part.delete();
    have = 0;
  }
  onBytes(have);
  if (have < size) {
    final client = HttpClient()
      ..userAgent = 'JustVideoEditor'
      ..connectionTimeout = const Duration(seconds: 30)
      ..idleTimeout = const Duration(seconds: 30);
    handle._client = client;
    try {
      var uri = Uri.parse(url);
      HttpClientResponse? response;
      for (var hop = 0; hop < 10 && response == null; hop++) {
        if (handle.cancelled) throw const DownloadCancelled();
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        if (token != null && token.isNotEmpty && uri.host == 'huggingface.co') {
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (have > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
        final r = await request.close();
        if (r.isRedirect || const [301, 302, 303, 307, 308].contains(r.statusCode)) {
          final location = r.headers.value(HttpHeaders.locationHeader);
          await r.drain<void>();
          if (location == null) throw const VideoEngineException('Download failed: bad redirect');
          uri = uri.resolve(location);
          continue;
        }
        response = r;
      }
      if (response == null) throw const VideoEngineException('Download failed: too many redirects');
      switch (response.statusCode) {
        case 206:
          break;
        case 200:
          // The server ignored the range: start over.
          have = 0;
        case 401 || 403:
          await response.drain<void>();
          throw VideoEngineException(
            token == null || token.isEmpty
                ? 'This file needs a Hugging Face account: add your access token and accept the model\'s terms on its page'
                : 'Hugging Face refused the download: accept the model\'s terms on its page, or check your token',
          );
        case 416:
          // Asked past the end: the partial file is wrong.
          await response.drain<void>();
          await part.delete();
          throw const VideoEngineException('Download interrupted; try again');
        default:
          await response.drain<void>();
          throw VideoEngineException('Download failed (HTTP ${response.statusCode})');
      }
      final out = await part.open(mode: have > 0 ? FileMode.append : FileMode.write);
      try {
        var done = have;
        var lastReport = 0;
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (handle.cancelled) throw const DownloadCancelled();
          buffer.add(chunk);
          // Fewer, larger writes.
          if (buffer.length >= 4 << 20) {
            await out.writeFrom(buffer.takeBytes());
          }
          done += chunk.length;
          if (done - lastReport >= 1 << 20) {
            lastReport = done;
            onBytes(done);
          }
        }
        if (buffer.isNotEmpty) await out.writeFrom(buffer.takeBytes());
        onBytes(done);
      } finally {
        await out.close();
      }
    } on DownloadCancelled {
      rethrow;
    } on SocketException catch (e) {
      if (handle.cancelled) throw const DownloadCancelled();
      throw VideoEngineException('Download failed: ${e.message}. It resumes where it stopped when you try again.');
    } on HttpException catch (e) {
      if (handle.cancelled) throw const DownloadCancelled();
      throw VideoEngineException('Download failed: ${e.message}. It resumes where it stopped when you try again.');
    } finally {
      client.close(force: true);
      handle._client = null;
    }
  }
  if (handle.cancelled) throw const DownloadCancelled();
  final got = part.lengthSync();
  if (got != size) {
    throw VideoEngineException('Download incomplete (${got ~/ (1 << 20)} of ${size ~/ (1 << 20)} MB); try again');
  }
  final digest = await Isolate.run(() => _sha256Of(part.path), debugName: 'jve-sha256');
  if (digest != sha256Hex) {
    await part.delete();
    throw const VideoEngineException('The download was damaged (checksum mismatch); try again');
  }
  await part.rename(path);
}

Future<String> _sha256Of(String path) async {
  final out = _DigestSink();
  final input = sha256.startChunkedConversion(out);
  final file = await File(path).open();
  try {
    final buffer = Uint8List(8 << 20);
    while (true) {
      final n = await file.readInto(buffer);
      if (n == 0) break;
      input.add(Uint8List.sublistView(buffer, 0, n));
    }
  } finally {
    await file.close();
  }
  input.close();
  return out.value.toString();
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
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
      final start = e.localHeaderOffset + 30 + header.getUint16(26, Endian.little) + header.getUint16(28, Endian.little);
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
