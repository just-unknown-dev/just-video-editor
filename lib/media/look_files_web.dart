import 'package:just_video_engine/web_files.dart';

/// Imported LUTs live in the browser's storage (or are `data:` URIs).
Future<String?> readFileUri(String uri) async {
  try {
    return await WebFiles.readText(uri);
  } on Object {
    return null;
  }
}
