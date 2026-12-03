import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import 'embedding_service.dart';
import 'private_store.dart';

/// Local persistence for ghost threads, each serialized as JSON.
class StorageService {
  StorageService(this.store);

  static const _embeddingBackfillKey = 'embedding_backfill_v1';
  final PrivateStore store;
  final _changes = StreamController<String>.broadcast();
  Stream<String> get changes => _changes.stream;

  Future<T> threads<T>(Future<T> Function(Box<String>) action) =>
      store.transaction(
        (db) async => action(await db.box<String>(PrivateStore.threads)),
      );

  Future<T> metadata<T>(Future<T> Function(Box<dynamic>) action) =>
      store.transaction(
        (db) async => action(await db.box<dynamic>(PrivateStore.meta)),
      );

  Future<int> backfillEmbeddings(EmbeddingService embeddings) =>
      store.transaction((db) async {
        final flags = await db.box<dynamic>(PrivateStore.meta);
        if (flags.get(_embeddingBackfillKey) == true) return 0;
        final box = await db.box<String>(PrivateStore.threads);
        final changes = <String, String>{};
        for (final thread in _readAll(box)) {
          if (thread.content.trim().isNotEmpty &&
              thread.embedding.every((value) => value == 0)) {
            changes[thread.id] = thread
                .copyWith(embedding: embeddings.embed(thread.content))
                .toJson();
          }
        }
        await box.putAll(changes);
        await flags.put(_embeddingBackfillKey, true);
        return changes.length;
      });

  Future<Uint8List?> readAttachment(String id) => store.transaction((db) async {
    final box = await db.box<Uint8List>(PrivateStore.attachments);
    return box.get(id);
  });

  Future<Map<String, Uint8List>> readAttachments(Iterable<String> ids) =>
      store.transaction((db) async {
        final box = await db.box<Uint8List>(PrivateStore.attachments);
        return {for (final id in ids) id: ?box.get(id)};
      });

  Future<void> saveCapture(
    GhostThread thread,
    Iterable<AttachmentData> media,
  ) async {
    await store.transaction((db) async {
      final bytes = await db.box<Uint8List>(PrivateStore.attachments);
      final threads = await db.box<String>(PrivateStore.threads);
      final values = {for (final item in media) item.attachment.id: item.bytes};
      for (final value in values.values) {
        if (value.isEmpty || value.length > AttachmentKind.maxBytes) {
          throw const FormatException('Attachment exceeds the storage limit.');
        }
      }
      await bytes.putAll(values);
      try {
        await threads.put(thread.id, thread.toJson());
      } on Object {
        await bytes.deleteAll(values.keys);
        rethrow;
      }
    });
    _changes.add(thread.id);
  }

  Future<void> saveThread(GhostThread thread) async {
    await threads((box) => box.put(thread.id, thread.toJson()));
    _changes.add(thread.id);
  }

  Future<void> updateThread(GhostThread thread) => saveThread(thread);

  Future<GhostThread?> mutateThread(
    String id,
    GhostThread Function(GhostThread) update,
  ) => threads((box) async {
    final raw = box.get(id);
    if (raw == null) return null;
    final next = update(GhostThread.fromJson(raw));
    await box.put(id, next.toJson());
    _changes.add(id);
    return next;
  });

  Future<List<GhostThread>> getAllThreads() => threads(
    (box) async =>
        _readAll(box).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );

  Future<List<GhostThread>> getActiveThreads() async =>
      (await getAllThreads()).where((thread) => thread.isActive).toList();

  Future<GhostThread?> getThread(String id) => threads((box) async {
    final raw = box.get(id);
    return raw == null ? null : GhostThread.fromJson(raw);
  });

  Future<int> restoreThreads(
    List<GhostThread> incoming,
    Map<String, Uint8List> attachments, {
    required bool replace,
  }) => store.transaction((db) async {
    final threads = await db.box<String>(PrivateStore.threads);
    final media = await db.box<Uint8List>(PrivateStore.attachments);
    final rows = <String, String>{};
    final copies = <String, Uint8List>{};
    for (final thread in incoming) {
      if (!replace && threads.containsKey(thread.id)) continue;
      for (final attachment in thread.attachments) {
        final bytes = attachments[attachment.id];
        if (bytes == null) {
          throw const FormatException('Missing backup attachment.');
        }
        if (!replace &&
            media.containsKey(attachment.id) &&
            !listEquals(media.get(attachment.id), bytes)) {
          throw const FormatException('An attachment ID already exists.');
        }
        copies[attachment.id] = bytes;
      }
      rows[thread.id] = thread.toJson();
    }
    await media.putAll(copies);
    await threads.putAll(rows);
    if (replace) {
      await threads.deleteAll(
        threads.keys.where((id) => !rows.containsKey(id)).toList(),
      );
      await media.deleteAll(
        media.keys.where((id) => !copies.containsKey(id)).toList(),
      );
    }
    return rows.length;
  });

  Future<void> softDeleteThread(String id) async {
    await mutateThread(id, (thread) => thread.copyWith(isActive: false));
  }

  static Iterable<GhostThread> _readAll(Box<String> box) sync* {
    for (final raw in box.values) {
      try {
        yield GhostThread.fromJson(raw);
      } on FormatException {
        debugPrint('Skipping an unreadable GhostThread record.');
      }
    }
  }
}
