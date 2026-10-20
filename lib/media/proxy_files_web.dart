import 'package:just_video_engine/web_files.dart';

Future<bool> exists(String uri) => WebFiles.exists(uri);

Future<void> delete(String uri) => WebFiles.delete(uri);
