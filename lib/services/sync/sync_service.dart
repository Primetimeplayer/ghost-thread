import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;

import '../../models/ghost_thread.dart';
import '../attachment_codec.dart';
import '../embedding_service.dart';
import '../private_store.dart';
import '../storage_service.dart';
import 'pairing.dart';
import 'sync_cipher.dart';
import 'thread_merge.dart';

class SyncService {
  const SyncService(this.storage);

  final StorageService storage;
  static const _identity = 'identity';
  static String _peerKey(String id) => 'peer:$id';

  Future<String> identity() => storage.store.transaction((db) async {
    final box = await db.box<String>(PrivateStore.sync);
    final existing = box.get(_identity);
    if (existing != null) return existing;
    final id = randomToken();
    await box.put(_identity, id);
    return id;
  });

  Future<List<SyncPeer>> peers() => storage.store.transaction((db) async {
    final box = await db.box<String>(PrivateStore.sync);
    return [
      for (final key in box.keys.whereType<String>())
        if (key.startsWith('peer:')) _decodePeer(box.get(key)!),
    ]..sort((a, b) => a.name.compareTo(b.name));
  });

  Future<SyncPeer?> peer(String id) => storage.store.transaction((db) async {
    final box = await db.box<String>(PrivateStore.sync);
    final row = box.get(_peerKey(id));
    return row == null ? null : _decodePeer(row);
  });

  Future<void> savePeer(SyncPeer peer) => storage.store.transaction((db) async {
    final box = await db.box<String>(PrivateStore.sync);
    await box.put(_peerKey(peer.id), jsonEncode(peer.toMap()));
    await box.delete('received:${peer.id}');
  });

  Future<void> unpair(String id) => storage.store.transaction((db) async {
    final box = await db.box<String>(PrivateStore.sync);
    await box.deleteAll([_peerKey(id), 'received:$id']);
  });

  Future<Uint8List> exportFile(SyncPeer peer) async =>
      (await packetFor(peer, SyncPurpose.file, randomToken())).encode();

  Future<int> importFile(Uint8List bytes) =>
      acceptPacket(SyncPacket.decode(bytes), SyncPurpose.file);

  Future<SyncPacket> packetFor(
    SyncPeer peer,
    SyncPurpose purpose,
    String session,
  ) async {
    final id = await identity();
    final data = await storage.store.transaction((db) async {
      final keys = await db.box<String>(PrivateStore.sync);
      final current = keys.get(_peerKey(peer.id));
      if (current == null || _decodePeer(current).key != peer.key) {
        throw const FormatException('This device is no longer paired.');
      }
      final box = await db.box<String>(PrivateStore.threads);
      final images = await db.box<Uint8List>(PrivateStore.attachments);
      final threads = box.values.map(GhostThread.fromJson).toList();
      final attachments = <String, String>{};
      for (final item in threads.expand((thread) => thread.attachments)) {
        if (attachments.containsKey(item.id)) continue;
        final bytes = images.get(item.id);
        if (bytes == null) {
          throw const FormatException('A stored attachment is missing.');
        }
        attachments[item.id] = base64Encode(bytes);
      }
      return {
        'type': 'ghostthread-sync',
        'threads': threads.map((thread) => _syncFields(thread)).toList(),
        'attachments': attachments,
      };
    });
    return SyncCipher.seal(
      localId: id,
      peer: peer,
      purpose: purpose,
      session: session,
      contents: data,
    );
  }

  Future<int> acceptPacket(
    SyncPacket packet,
    SyncPurpose purpose, {
    String? session,
  }) async {
    final id = await identity();
    final known = await peer(packet.sender);
    if (known == null) {
      throw const FormatException('Pair with the sending device first.');
    }
    final decoded = await SyncCipher.open(
      packet: packet,
      localId: id,
      peer: known,
      purpose: purpose,
      session: session,
    );
    final records = decoded['threads'];
    if (decoded['type'] != 'ghostthread-sync' ||
        records is! List ||
        records.length > 20000) {
      throw const FormatException('Invalid sync records.');
    }
    final incoming = <String, GhostThread>{};
    for (final entry in records) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('Invalid thought.');
      }
      final thread = GhostThread.fromMap(entry);
      if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(thread.id) ||
          incoming.containsKey(thread.id)) {
        throw const FormatException('Invalid or duplicate thought ID.');
      }
      incoming[thread.id] = thread.deletedAt == null
          ? thread
          : thread.deleted(thread.deletedAt!);
    }
    final attachments = AttachmentCodec.decode(
      decoded['attachments'],
      incoming.values,
    );
    final changed = await storage.store.transaction((db) async {
      final peers = await db.box<String>(PrivateStore.sync);
      final saved = peers.get(_peerKey(known.id));
      if (saved == null || _decodePeer(saved).key != known.key) {
        throw const FormatException(
          'The device was unpaired before the transfer finished.',
        );
      }
      final replayKey = 'received:${known.id}';
      final seen = (jsonDecode(peers.get(replayKey) ?? '[]') as List)
          .cast<String>();
      final receipt = '${purpose.name}:${packet.session}';
      if (seen.contains(receipt)) return <String>[];
      final box = await db.box<String>(PrivateStore.threads);
      final media = await db.box<Uint8List>(PrivateStore.attachments);
      final all = {
        for (final row in box.values.map(GhostThread.fromJson)) row.id: row,
      };
      final old = Map<String, GhostThread>.of(all);
      const embeddings = EmbeddingService();
      for (final thread in incoming.values) {
        final existing = all[thread.id];
        var merged = existing == null
            ? thread
            : ThreadMerge.merge(existing, thread);
        if (merged.deletedAt == null) {
          merged = merged.copyWith(
            embedding: embeddings.embed(merged.searchableText),
            embeddingVersion: embeddings.version,
            surfaceCount: existing?.surfaceCount,
            lastSurfaced: existing?.lastSurfaced,
            snoozedUntil: existing?.snoozedUntil,
          );
        }
        all[thread.id] = merged;
      }
      _restoreReciprocalLinks(all);
      final changes = <String, String>{};
      final imports = <String, Uint8List>{};
      final kept = <String>{};
      for (final thread in all.values) {
        final raw = thread.toJson();
        if (raw != old[thread.id]?.toJson()) changes[thread.id] = raw;
        for (final attachment in thread.attachments) {
          kept.add(attachment.id);
          final import = attachments[attachment.id];
          final current = media.get(attachment.id);
          if (current == null && import != null) {
            imports[attachment.id] = import;
          } else if (current != null &&
              import != null &&
              !listEquals(current, import)) {
            throw const FormatException(
              'An attachment ID has conflicting content.',
            );
          } else if (current == null) {
            throw const FormatException('A sync attachment is missing.');
          }
        }
      }
      await media.putAll(imports);
      await box.putAll(changes);
      await media.deleteAll(
        media.keys.where((id) => !kept.contains(id)).toList(),
      );
      await peers.putAll({
        _peerKey(known.id): jsonEncode(
          _decodePeer(saved).synced(DateTime.now()).toMap(),
        ),
        replayKey: jsonEncode([receipt, ...seen.take(1023)]),
      });
      return changes.keys.toList();
    });
    storage.notifyChanged(changed);
    return changed.length;
  }

  static Map<String, dynamic> _syncFields(GhostThread row) => row.toMap()
    ..remove('imagePath')
    ..remove('embedding')
    ..remove('embeddingVersion')
    ..remove('lastSurfaced')
    ..remove('surfaceCount')
    ..remove('snoozedUntil');

  static SyncPeer _decodePeer(String data) =>
      SyncPeer.fromMap(jsonDecode(data) as Map<String, dynamic>);

  static void _restoreReciprocalLinks(Map<String, GhostThread> rows) {
    final edges = {
      for (final row in rows.values)
        if (row.deletedAt == null)
          row.id: row.linkedIds
              .where(
                (id) =>
                    id != row.id &&
                    rows[id]?.deletedAt == null &&
                    rows.containsKey(id),
              )
              .toSet(),
    };
    for (final entry in edges.entries.toList()) {
      final source = rows[entry.key]!;
      for (final target in entry.value.toList()) {
        final linked = rows[target]!;
        final other = edges[target]!;
        if (other.contains(source.id)) continue;
        final from = source.updatedAt ?? source.createdAt;
        final to = linked.updatedAt ?? linked.createdAt;
        if (!to.isAfter(from)) {
          other.add(source.id);
        } else {
          entry.value.remove(target);
        }
      }
    }
    for (final entry in edges.entries) {
      final current = rows[entry.key]!;
      final next = entry.value.toList()..sort();
      if (!listEquals(current.linkedIds, next)) {
        rows[entry.key] = current.copyWith(linkedIds: next);
      }
    }
  }
}
