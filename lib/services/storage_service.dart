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

  final PrivateStore store;
  final _changes = StreamController<String>.broadcast();
  Stream<String> get changes => _changes.stream;

  void notifyChanged(Iterable<String> ids) {
    for (final id in ids) {
      _changes.add(id);
    }
  }

  Future<T> threads<T>(Future<T> Function(Box<String>) action) =>
      store.transaction(
        (db) async => action(await db.box<String>(PrivateStore.threads)),
      );

  Future<T> metadata<T>(Future<T> Function(Box<dynamic>) action) =>
      store.transaction(
        (db) async => action(await db.box<dynamic>(PrivateStore.meta)),
      );

  Stream<({int done, int total})> reembed(EmbeddingProvider embeddings) async* {
    final missing = (await getAllThreads())
        .where((thread) => thread.embeddingVersion != embeddings.version)
        .map((thread) => thread.id)
        .toList();
    yield (done: 0, total: missing.length);
    for (var start = 0; start < missing.length; start += 24) {
      final batch = missing.skip(start).take(24);
      await threads((box) async {
        final changes = <String, String>{};
        for (final id in batch) {
          final raw = box.get(id);
          if (raw == null) continue;
          final thread = GhostThread.fromJson(raw);
          if (thread.embeddingVersion == embeddings.version) continue;
          changes[id] = thread
              .copyWith(
                embedding: embeddings.embed(thread.searchableText),
                embeddingVersion: embeddings.version,
              )
              .toJson();
        }
        await box.putAll(changes);
      });
      for (final id in batch) {
        _changes.add(id);
      }
      yield (
        done: (start + 24).clamp(0, missing.length),
        total: missing.length,
      );
      await Future<void>.delayed(Duration.zero);
    }
  }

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
        _readAll(box).where((thread) => thread.deletedAt == null).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );

  Future<List<GhostThread>> getActiveThreads() async => (await getAllThreads())
      .where((thread) => thread.isActive && !thread.archived)
      .toList();

  Future<GhostThread?> getThread(String id) => threads((box) async {
    final raw = box.get(id);
    final thread = raw == null ? null : GhostThread.fromJson(raw);
    return thread?.deletedAt == null ? thread : null;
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
      final now = DateTime.now();
      await threads.putAll({
        for (final thread in _readAll(threads))
          if (!rows.containsKey(thread.id) && thread.deletedAt == null)
            thread.id: thread.deleted(now).toJson(),
      });
      await media.deleteAll(
        media.keys.where((id) => !copies.containsKey(id)).toList(),
      );
    }
    return rows.length;
  });

  Future<void> linkThreads(
    String first,
    String second, {
    required bool linked,
  }) async {
    if (first == second) return;
    await threads((box) async {
      final a = box.get(first);
      final b = box.get(second);
      if (a == null || b == null) throw StateError('A thought is unavailable.');
      final now = DateTime.now();
      GhostThread update(String raw, String other) {
        final thread = GhostThread.fromJson(raw);
        final links = thread.linkedIds.toSet();
        if (linked) {
          links.add(other);
        } else {
          links.remove(other);
        }
        return thread.copyWith(linkedIds: links.toList(), updatedAt: now);
      }

      await box.putAll({
        first: update(a, second).toJson(),
        second: update(b, first).toJson(),
      });
    });
    _changes.add(first);
    _changes.add(second);
  }

  Future<void> softDeleteThread(String id) async {
    await mutateThread(
      id,
      (thread) => thread.copyWith(isActive: false, updatedAt: DateTime.now()),
    );
  }

  Future<void> permanentlyDelete(String id, {DateTime? now}) async {
    final removed = await store.transaction((db) async {
      final threads = await db.box<String>(PrivateStore.threads);
      final raw = threads.get(id);
      if (raw == null) return false;
      final thread = GhostThread.fromJson(raw);
      if (thread.deletedAt != null) return false;
      await threads.put(id, thread.deleted(now ?? DateTime.now()).toJson());
      final keep = _readAll(threads)
          .expand((item) => item.attachments)
          .map((item) => item.id)
          .toSet();
      final media = await db.box<Uint8List>(PrivateStore.attachments);
      await media.deleteAll(
        thread.attachments
            .map((item) => item.id)
            .where((id) => !keep.contains(id))
            .toList(),
      );
      await threads.compact();
      await media.compact();
      return true;
    });
    if (removed) notifyChanged([id]);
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
