import 'dart:convert';

import '../../models/ghost_thread.dart';

abstract final class ThreadMerge {
  static GhostThread merge(GhostThread local, GhostThread remote) {
    if (local.id != remote.id) throw ArgumentError('Thread IDs differ.');
    final winner = _compare(local, remote) >= 0 ? local : remote;
    if (local.deletedAt != null || remote.deletedAt != null) {
      final deleted = [
        local.deletedAt,
        remote.deletedAt,
      ].nonNulls.reduce(_latest);
      return winner.deleted(deleted);
    }

    final notes = <String, ThreadNote>{};
    for (final note in [...local.notes, ...remote.notes]) {
      final previous = notes[note.id];
      if (previous == null || _noteCompare(note, previous) > 0) {
        notes[note.id] = note;
      }
    }
    final ordered = notes.values.toList()
      ..sort((a, b) {
        final time = a.at.compareTo(b.at);
        return time != 0 ? time : a.id.compareTo(b.id);
      });
    return winner.copyWith(
      // A killed ID cannot become active again on a peer that missed the kill.
      isActive: local.isActive && remote.isActive,
      notes: ordered,
    );
  }

  static int _compare(GhostThread a, GhostThread b) {
    final aTime = a.updatedAt ?? a.editedAt ?? a.createdAt;
    final bTime = b.updatedAt ?? b.editedAt ?? b.createdAt;
    final time = aTime.compareTo(bTime);
    if (time != 0) return time;
    return _key(a).compareTo(_key(b));
  }

  static String _key(GhostThread thread) {
    // Learning, old local file paths, and derived embeddings never choose a
    // winner for user-edited fields when clocks record the same instant.
    final data = thread.toMap()
      ..remove('notes')
      ..remove('surfaceCount')
      ..remove('lastSurfaced')
      ..remove('snoozedUntil')
      ..remove('embedding')
      ..remove('embeddingVersion')
      ..remove('imagePath')
      ..remove('isActive');
    return jsonEncode(_canonical(data));
  }

  static Object? _canonical(Object? data) {
    if (data is Map<String, dynamic>) {
      final keys = data.keys.toList()..sort();
      return {for (final key in keys) key: _canonical(data[key])};
    }
    if (data is List) return data.map(_canonical).toList();
    return data;
  }

  static int _noteCompare(ThreadNote a, ThreadNote b) {
    final time = a.at.compareTo(b.at);
    return time == 0 ? a.text.compareTo(b.text) : time;
  }

  static DateTime _latest(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
}
