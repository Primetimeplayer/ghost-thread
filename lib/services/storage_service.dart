import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../models/ghost_thread.dart';
import 'embedding_service.dart';
import 'private_store.dart';

/// Local persistence for ghost threads, each serialized as JSON.
class StorageService {
  StorageService(this.store);

  static const _embeddingBackfillKey = 'embedding_backfill_v1';
  final PrivateStore store;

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

  Future<void> saveThread(GhostThread thread) =>
      threads((box) => box.put(thread.id, thread.toJson()));

  Future<void> updateThread(GhostThread thread) => saveThread(thread);

  Future<GhostThread?> mutateThread(
    String id,
    GhostThread Function(GhostThread) update,
  ) => threads((box) async {
    final raw = box.get(id);
    if (raw == null) return null;
    final next = update(GhostThread.fromJson(raw));
    await box.put(id, next.toJson());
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

  Future<void> clearThreads() => threads((box) async => box.clear());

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
