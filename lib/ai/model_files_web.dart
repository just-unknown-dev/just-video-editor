/// Browsers cannot keep multi-gigabyte models or run the runtime.
library;

const supported = false;

String join(String a, String b) => '$a/$b';

Future<String> storageRoot() async => '';

bool isComplete(String path, int size) => false;

int partialBytes(String path) => 0;

bool exists(String path) => false;

Future<void> deletePath(String path) async {}

Future<void> writeText(String path, String text) async {}

String? readText(String path) => null;

class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

class DownloadHandle {
  bool cancelled = false;

  void cancel() => cancelled = true;
}

Future<void> download({
  required String url,
  required String path,
  required int size,
  required String sha256Hex,
  required DownloadHandle handle,
  required void Function(int bytes) onBytes,
  String? token,
}) async => throw UnsupportedError('Models cannot be downloaded in the browser');

Future<void> unzip(String archive, String directory) async =>
    throw UnsupportedError('Models cannot be downloaded in the browser');

String? findRuntimeLibrary(String directory) => null;

String get platformName => 'web';
