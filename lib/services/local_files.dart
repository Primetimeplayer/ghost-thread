import 'dart:typed_data';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';

import 'local_files_io.dart'
    if (dart.library.js_interop) 'local_files_web.dart'
    as platform;

abstract final class LocalFiles {
  static Future<Uint8List?> pick(
    List<String> extensions, {
    int limit = 64 * 1024 * 1024,
  }) => platform.openLocalFile(extensions, limit);

  static Future<void> share(
    String name,
    String mime,
    Uint8List bytes, {
    Rect? origin,
  }) async {
    if (await platform.saveDesktopFile(name, mime, bytes)) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: name, mimeType: mime)],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
  }
}
