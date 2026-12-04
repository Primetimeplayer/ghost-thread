import 'dart:typed_data';

enum AttachmentKind {
  photo,
  voice;

  static const maxBytes = 20 * 1024 * 1024;

  static const extensions = {
    'image/jpeg': 'jpg',
    'audio/mp4': 'm4a',
    'audio/wav': 'wav',
  };
}

class ThreadAttachment {
  const ThreadAttachment({
    required this.id,
    required this.kind,
    required this.mimeType,
  });

  final String id;
  final AttachmentKind kind;
  final String mimeType;

  String get extension => AttachmentKind.extensions[mimeType]!;

  Map<String, dynamic> toMap() => {
    'id': id,
    'kind': kind.name,
    'mimeType': mimeType,
  };

  factory ThreadAttachment.fromMap(Map<String, dynamic> map) {
    final id = map['id'] as String;
    final kind = AttachmentKind.values.byName(map['kind'] as String);
    final mime = map['mimeType'] as String;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ||
        !AttachmentKind.extensions.containsKey(mime) ||
        (kind == AttachmentKind.photo) != (mime == 'image/jpeg')) {
      throw const FormatException('Invalid attachment.');
    }
    return ThreadAttachment(id: id, kind: kind, mimeType: mime);
  }
}

class AttachmentData {
  const AttachmentData(this.attachment, this.bytes);
  final ThreadAttachment attachment;
  final Uint8List bytes;
}

enum TranscriptState { pending, available, unavailable }
