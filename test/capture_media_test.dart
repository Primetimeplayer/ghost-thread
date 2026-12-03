import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/services/capture_media_service.dart';
import 'package:image/image.dart' as image;

void main() {
  test('re-encoding a photo strips capture metadata and limits its size', () {
    final source = image.Image(width: 1800, height: 150);
    source.exif.imageIfd[0x010f] = 'private camera identifier';
    final encoded = image.encodeJpg(source);
    expect(image.decodeImage(encoded)!.exif.imageIfd[0x010f], isNotNull);
    final sanitized = image.decodeImage(
      CaptureMediaService.sanitizePhoto(encoded),
    )!;
    expect(sanitized.width, 1600);
    expect(sanitized.height, 133);
    expect(sanitized.exif.isEmpty, isTrue);
  });
}
