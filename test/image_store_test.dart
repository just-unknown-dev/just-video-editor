import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_video_editor/media/image_store.dart';

void main() {
  test('PNG size comes from the header (no decoder, so it works on the web)', () async {
    final header = BytesBuilder()
      ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) // signature
      ..add(const [0, 0, 0, 13]) // IHDR length
      ..add('IHDR'.codeUnits)
      ..add(const [0, 0, 0x07, 0x80]) // 1920
      ..add(const [0, 0, 0x04, 0x38]) // 1080
      ..add(const [8, 6, 0, 0, 0]);
    expect(await ImageStore.pngSize(Uint8List.fromList(header.takeBytes())), (1920, 1080));
  });
}
