import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import 'coarse_place.dart';
import 'crypto_service.dart';
import 'storage_service.dart';

class MarkdownExport {
  const MarkdownExport(this.storage, {this.crypto = const CryptoService()});

  final StorageService storage;
  final CryptoService crypto;

  Future<Uint8List> create(Map<String, String> places) async {
    final threads = await storage.getAllThreads();
    final names = {
      for (final thread in threads)
        thread.id:
            'thought-${base64Url.encode(utf8.encode(thread.id)).replaceAll('=', '')}',
    };
    final files = Archive();
    final paths = <String>{};
    final media = await storage.readAttachments(
      threads
          .expand((thread) => thread.attachments)
          .map((item) => item.id)
          .toSet(),
    );
    for (final thread in threads) {
      final body = render(thread, names, places);
      final encoded = utf8.encode(body);
      files.addFile(
        ArchiveFile('${names[thread.id]}.md', encoded.length, encoded),
      );
      for (final attachment in thread.attachments) {
        final bytes = media[attachment.id];
        if (bytes == null) {
          throw const FormatException('A stored attachment is missing.');
        }
        final name = filePath(attachment);
        if (paths.add(name)) {
          files.addFile(ArchiveFile(name, bytes.length, bytes));
        }
      }
    }
    return Uint8List.fromList(ZipEncoder().encode(files));
  }

  static String filePath(ThreadAttachment item) =>
      'attachments/${item.id}.${item.extension}';

  static String render(
    GhostThread thread,
    Map<String, String> names,
    Map<String, String> places,
  ) {
    final saved = thread.contextAtCreation[CoarsePlace.key];
    final label = CoarsePlace.isValid(saved) ? places[saved] : null;
    final links = [
      for (final id in thread.linkedIds)
        if (names[id] case final name?) '[[$name]]',
    ];
    // JSON string and array literals are valid YAML flow values.
    final out = StringBuffer()
      ..writeln('---')
      ..writeln('id: ${jsonEncode(thread.id)}')
      ..writeln('created: ${jsonEncode(thread.createdAt.toIso8601String())}')
      ..writeln('tags: ${jsonEncode(thread.tags)}')
      ..writeln(
        'status: ${!thread.isActive
            ? 'killed'
            : thread.archived
            ? 'archived'
            : 'active'}',
      )
      ..writeln('links: ${jsonEncode(links)}');
    if (label != null) out.writeln('place: ${jsonEncode(label)}');
    out
      ..writeln('---')
      ..writeln()
      ..writeln(thread.content);
    if (thread.transcript.isNotEmpty) {
      out.writeln('\n## Transcript\n\n${thread.transcript}');
    }
    for (final note in thread.notes) {
      out.writeln('\n## ${note.at.toIso8601String()}\n\n${note.text}');
    }
    for (final item in thread.attachments) {
      out.writeln(
        '\n${item.kind == AttachmentKind.photo ? '!' : ''}'
        '[${item.kind == AttachmentKind.photo ? 'Photo' : 'Voice recording'}](${filePath(item)})',
      );
    }
    return out.toString();
  }

  Future<Uint8List> encrypt(Uint8List zip, String passphrase) async =>
      Uint8List.fromList(
        utf8.encode(
          await crypto.encryptJson({
            'type': 'ghostthread-markdown',
            'zip': base64Encode(zip),
          }, passphrase),
        ),
      );

  Future<Uint8List> decrypt(Uint8List envelope, String passphrase) async {
    final payload = await crypto.decryptJson(utf8.decode(envelope), passphrase);
    if (payload['type'] != 'ghostthread-markdown' ||
        payload['zip'] is! String) {
      throw const FormatException(
        'This file is not a GhostThread Markdown export.',
      );
    }
    return base64Decode(payload['zip'] as String);
  }
}
