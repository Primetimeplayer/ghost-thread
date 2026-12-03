import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/app_settings.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/models/thread_attachment.dart';
import 'package:ghost_thread/services/backup_service.dart';
import 'package:ghost_thread/services/private_store.dart';
import 'package:ghost_thread/services/storage_service.dart';

void main() {
  test(
    'an encrypted backup restores voice and photo bytes with the thread',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ghost-media-backup-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = await PrivateStore.open(
        testDirectory: directory.path,
        testKey: List.filled(32, 9),
      );
      final storage = StorageService(store);
      const voice = ThreadAttachment(
        id: 'voice',
        kind: AttachmentKind.voice,
        mimeType: 'audio/mp4',
      );
      const photo = ThreadAttachment(
        id: 'photo',
        kind: AttachmentKind.photo,
        mimeType: 'image/jpeg',
      );
      final thread = GhostThread(
        id: 'sample',
        content: 'synthetic for the backup',
        createdAt: DateTime(2026),
        attachments: [voice, photo],
      );
      await storage.saveCapture(thread, [
        AttachmentData(voice, Uint8List.fromList([0, 1, 2, 3])),
        AttachmentData(photo, Uint8List.fromList([255, 216, 255, 217])),
      ]);
      final backup = BackupService(storage: storage);
      final encrypted = await backup.createEnvelope(
        settings: const AppSettings(syncEnabled: true),
        passphrase: 'media passphrase',
      );
      expect(encrypted, isNot(contains(thread.content)));
      final read = await backup.readEnvelope(encrypted, 'media passphrase');
      expect(read.settings?.syncEnabled, isFalse);
      await storage.permanentlyDelete(thread.id);
      expect(await backup.restore(read, replace: true), 1);
      expect((await storage.getThread(thread.id))?.content, thread.content);
      expect(await storage.readAttachment('voice'), [0, 1, 2, 3]);
      expect(await storage.readAttachment('photo'), [255, 216, 255, 217]);
    },
  );
}
