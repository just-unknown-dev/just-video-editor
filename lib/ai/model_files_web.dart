/// Browsers cannot keep multi-gigabyte models or run the runtime.
library;

const supported = false;

String join(String a, String b) => '$a/$b';

Future<String> storageRoot() async => '';

bool isComplete(String path, int size) => false;

bool exists(String path) => false;

Future<void> deletePath(String path) async {}

Future<void> writeText(String path, String text) async {}

String? readText(String path) => null;

Future<void> unzip(String archive, String directory) async =>
    throw UnsupportedError('Models cannot be downloaded in the browser');

String? findRuntimeLibrary(String directory) => null;

String get platformName => 'web';
