import 'dart:io';

Future<bool> exists(String uri) => File.fromUri(Uri.parse(uri)).exists();

Future<void> delete(String uri) async {
  final file = File.fromUri(Uri.parse(uri));
  if (await file.exists()) await file.delete();
}
