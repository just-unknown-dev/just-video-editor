import 'dart:io';

/// Text of a `file://` URI (imported LUTs), or null if unreadable.
Future<String?> readFileUri(String uri) async {
  try {
    return await File.fromUri(Uri.parse(uri)).readAsString();
  } on Object {
    return null;
  }
}
