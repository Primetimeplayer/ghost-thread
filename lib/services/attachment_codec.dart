import 'dart:convert';
import 'dart:typed_data';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import 'storage_service.dart';

abstract final class AttachmentCodec {
  static Future<Map<String, String>> encode(
    StorageService storage,
    Iterable<GhostThread> threads,
  ) async {
    final ids = threads
        .expand((thread) => thread.attachments)
        .map((item) => item.id)
        .toSet();
    if (ids.isEmpty) return {};
    final bytes = await storage.readAttachments(ids);
    if (bytes.length != ids.length) {
      throw const FormatException('A stored attachment is missing.');
    }
    return bytes.map((id, data) => MapEntry(id, base64Encode(data)));
  }

  static Map<String, Uint8List> decode(
    Object? payload,
    Iterable<GhostThread> threads,
  ) {
    final ids = threads
        .expand((thread) => thread.attachments)
        .map((item) => item.id)
        .toSet();
    if (ids.isEmpty) return {};
    if (payload is! Map) throw const FormatException('Missing attachments.');
    return {for (final id in ids) id: _decodeBytes(payload[id])};
  }

  static Uint8List _decodeBytes(Object? value) {
    if (value is! String ||
        value.isEmpty ||
        value.length > (AttachmentKind.maxBytes + 2) ~/ 3 * 4) {
      throw const FormatException('Invalid attachment payload.');
    }
    final bytes = base64Decode(value);
    if (bytes.isEmpty || bytes.length > AttachmentKind.maxBytes) {
      throw const FormatException('Invalid attachment size.');
    }
    return bytes;
  }
}
