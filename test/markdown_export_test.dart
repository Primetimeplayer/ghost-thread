import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/models/thread_attachment.dart';
import 'package:ghost_thread/services/markdown_export.dart';

void main() {
  test(
    'exports Obsidian links, an attachment and only the named coarse place',
    () {
      final thread = GhostThread(
        id: 'a',
        content: 'A thought',
        createdAt: DateTime(2026),
        contextAtCreation: {'geohash': '9q8yyk', 'latitude': 37.7749},
        linkedIds: ['b'],
        tags: ['coffee'],
        archived: true,
        attachments: [
          const ThreadAttachment(
            id: 'photo',
            kind: AttachmentKind.photo,
            mimeType: 'image/jpeg',
          ),
        ],
      );
      final text = MarkdownExport.render(
        thread,
        {'a': 'thought-a', 'b': 'thought-b'},
        {'9q8yyk': 'Coffee shop'},
      );
      expect(text, contains('place: "Coffee shop"'));
      expect(text, contains('status: archived'));
      expect(text, contains('"[[thought-b]]"'));
      expect(text, contains('![Photo](attachments/photo.jpg)'));
      expect(text, isNot(contains('9q8yyk')));
      expect(text, isNot(contains('37.7749')));
    },
  );
}
