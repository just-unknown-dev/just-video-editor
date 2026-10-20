import 'dart:convert';
import 'dart:typed_data';

/// The web engine reads sounds from `data:` URIs.
Future<String> writeSound(String name, Uint8List bytes) async => 'data:audio/wav;base64,${base64Encode(bytes)}';
