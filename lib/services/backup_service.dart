import 'dart:typed_data';

import 'backup_storage_stub.dart' if (dart.library.io) 'backup_storage_io.dart';
import '../models/app_settings.dart';
import '../models/ghost_thread.dart';
import 'attachment_codec.dart';
import 'crypto_service.dart';
import 'storage_service.dart';

/// The decrypted contents of a backup file.
class BackupContents {
  const BackupContents({
    required this.threads,
    required this.settings,
    this.attachments = const {},
  });

  final List<GhostThread> threads;
  final AppSettings? settings;
  final Map<String, Uint8List> attachments;
}

/// Encrypted, local-only backups of every thread plus settings.
class BackupService {
  const BackupService({
    required this.storage,
    this.crypto = const CryptoService(),
  });

  final StorageService storage;
  final CryptoService crypto;

  Future<String> createBackup({
    required AppSettings settings,
    required String passphrase,
  }) async => writeBackupFile(
    await createEnvelope(settings: settings, passphrase: passphrase),
  );

  Future<String> createEnvelope({
    required AppSettings settings,
    required String passphrase,
  }) async {
    final threads = await storage.getAllThreads();
    return crypto.encryptJson(<String, dynamic>{
      'type': 'ghost_thread_backup',
      'version': 2,
      'attachments': await AttachmentCodec.encode(storage, threads),
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settings.toMap()
        ..remove('syncEnabled')
        ..remove('lanSyncEnabled')
        ..remove('sharedThreadsEnabled'),
      'threads': <Map<String, dynamic>>[
        for (final thread in threads) thread.toMap(),
      ],
    }, passphrase);
  }

  Future<List<String>> listBackups() => listBackupFiles();

  /// Decrypts a backup file. Throws [CryptoException] on a wrong passphrase.
  Future<BackupContents> readBackup({
    required String path,
    required String passphrase,
  }) async => readEnvelope(await readBackupFile(path), passphrase);

  Future<BackupContents> readEnvelope(
    String envelope,
    String passphrase,
  ) async {
    final data = await crypto.decryptJson(envelope, passphrase);

    if (data['type'] != 'ghost_thread_backup') {
      throw const CryptoException('This file is not a GhostThread backup.');
    }

    final threads = <GhostThread>[];
    for (final raw in data['threads'] as List? ?? const <Object?>[]) {
      if (raw is Map) {
        threads.add(GhostThread.fromMap(Map<String, dynamic>.from(raw)));
      }
    }

    final settingsRaw = data['settings'];
    return BackupContents(
      threads: threads,
      attachments: AttachmentCodec.decode(data['attachments'], threads),
      settings: settingsRaw is Map
          ? AppSettings.fromMap(Map<String, dynamic>.from(settingsRaw))
          : null,
    );
  }

  /// Restores [backup], either replacing everything or merging new ids only.
  /// Returns how many threads were written.
  Future<int> restore(BackupContents backup, {required bool replace}) async {
    return storage.restoreThreads(
      backup.threads,
      backup.attachments,
      replace: replace,
    );
  }
}
