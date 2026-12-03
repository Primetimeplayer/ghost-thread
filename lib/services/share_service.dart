import 'dart:ui';

import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import 'attachment_codec.dart';
import 'crypto_service.dart';
import 'embedding_service.dart';
import 'storage_service.dart';
import 'sync/pairing.dart';
import 'sync/sync_cipher.dart';
import 'sync/sync_service.dart';

class ShareService {
  const ShareService({this.crypto = const CryptoService(), this.storage});

  static const payloadPrefix = 'GHOSTTHREAD-PRIVATE:';
  static const pairedPrefix = 'GHOSTTHREAD-PAIRED:';
  final CryptoService crypto;
  final StorageService? storage;

  Future<Map<String, dynamic>> _data(GhostThread thread) async {
    if (thread.attachments.isNotEmpty && storage == null) {
      throw const FormatException('Attachments could not be opened.');
    }
    return {
      'type': 'ghost_thread',
      'version': 2,
      'thread': thread.toMap()
        ..remove('imagePath')
        ..remove('linkedIds')
        ..remove('embedding')
        ..remove('embeddingVersion')
        ..remove('lastSurfaced')
        ..remove('surfaceCount')
        ..remove('snoozedUntil'),
      'attachments': storage == null
          ? {}
          : await AttachmentCodec.encode(storage!, [thread]),
    };
  }

  Future<String> createPayload(GhostThread thread, String passphrase) async =>
      '$payloadPrefix${await crypto.encryptJson(await _data(thread), passphrase)}';

  Future<String> createPairedPayload(
    GhostThread thread,
    SyncService sync,
    SyncPeer peer,
  ) async {
    final current = await sync.peer(peer.id);
    if (current == null || current.key != peer.key) {
      throw const FormatException('Pair with the recipient first.');
    }
    final packet = await SyncCipher.seal(
      localId: await sync.identity(),
      peer: peer,
      purpose: SyncPurpose.share,
      session: randomToken(),
      contents: await _data(thread),
    );
    return '$pairedPrefix${encodeKey(packet.encode())}';
  }

  Future<GhostThread> importPayload(String payload, String passphrase) async {
    final loaded = await readPayload(payload, passphrase: passphrase);
    if (loaded.media.isNotEmpty) {
      throw const FormatException(
        'Use the private share importer for attachments.',
      );
    }
    return loaded.thread;
  }

  Future<({GhostThread thread, List<AttachmentData> media})> readPayload(
    String payload, {
    String? passphrase,
    SyncService? sync,
  }) async {
    final trimmed = payload.trim();
    final Map<String, dynamic> data;
    if (trimmed.startsWith(pairedPrefix)) {
      if (sync == null) {
        throw const FormatException(
          'Enable device pairing to import this share.',
        );
      }
      final packet = SyncPacket.decode(
        decodeToken(trimmed.substring(pairedPrefix.length)),
      );
      final peer = await sync.peer(packet.sender);
      if (peer == null) {
        throw const FormatException('Pair with the sender first.');
      }
      data = await SyncCipher.open(
        packet: packet,
        localId: await sync.identity(),
        peer: peer,
        purpose: SyncPurpose.share,
      );
    } else {
      final blob = trimmed.startsWith(payloadPrefix)
          ? trimmed.substring(payloadPrefix.length)
          : trimmed;
      data = await crypto.decryptJson(blob, passphrase ?? '');
    }
    final raw = data['thread'];
    if (data['type'] != 'ghost_thread' || raw is! Map) {
      throw const CryptoException('This payload is not a shared thread.');
    }
    final threadId = const Uuid().v4();
    final record = Map<String, dynamic>.from(raw)
      ..['id'] = threadId
      ..['linkedIds'] = <String>[]
      ..['isActive'] = true
      ..['archived'] = false
      ..['pinned'] = false
      ..['deletedAt'] = null
      ..['updatedAt'] = DateTime.now().toIso8601String();
    if (DateTime.tryParse(record['createdAt'] as String? ?? '') == null) {
      record['createdAt'] = DateTime.now().toIso8601String();
    }
    final old = GhostThread.fromMap(record);
    final bytes = AttachmentCodec.decode(data['attachments'], [old]);
    final media = [
      for (final item in old.attachments)
        AttachmentData(
          ThreadAttachment(
            id: const Uuid().v4(),
            kind: item.kind,
            mimeType: item.mimeType,
          ),
          bytes[item.id]!,
        ),
    ];
    if (old.searchableText.trim().isEmpty && media.isEmpty) {
      throw const CryptoException('The shared thread is empty.');
    }
    const embeddings = EmbeddingService();
    return (
      thread: old.copyWith(
        attachments: media.map((item) => item.attachment).toList(),
        embedding: embeddings.embed(old.searchableText),
        embeddingVersion: embeddings.version,
      ),
      media: media,
    );
  }

  Future<void> shareThread({
    required GhostThread thread,
    required String passphrase,
    Rect? sharePositionOrigin,
  }) async {
    final payload = await createPayload(thread, passphrase);
    await SharePlus.instance.share(
      ShareParams(
        text: payload,
        subject: 'GhostThread private thought',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
