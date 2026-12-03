import 'dart:convert';

import '../services/coarse_place.dart';
import 'thread_attachment.dart';

class ThreadNote {
  const ThreadNote({required this.id, required this.text, required this.at});

  final String id;
  final String text;
  final DateTime at;

  Map<String, dynamic> toMap() => {
    'id': id,
    'text': text,
    'at': at.toIso8601String(),
  };

  factory ThreadNote.fromMap(Map<String, dynamic> map) => ThreadNote(
    id: map['id'] as String,
    text: map['text'] as String,
    at: DateTime.parse(map['at'] as String),
  );
}

/// A thought the user started but has not finished or dismissed yet.
class GhostThread {
  const GhostThread({
    required this.id,
    required this.content,
    required this.createdAt,
    this.imagePath,
    this.attachments = const [],
    this.transcript = '',
    this.transcriptState,
    this.editedAt,
    this.updatedAt,
    this.deletedAt,
    this.embeddingVersion = '',
    this.tags = const [],
    this.linkedIds = const [],
    this.archived = false,
    this.pinned = false,
    this.notes = const [],
    this.contextAtCreation = const <String, dynamic>{},
    this.embedding = const <double>[],
    this.isActive = true,
    this.lastSurfaced,
    this.snoozedUntil,
    this.surfaceCount = 0,
  });

  /// Stable identifier, generated with `uuid` at capture time.
  final String id;

  /// The raw text the user captured.
  final String content;

  /// Optional path to an image attached at capture time.
  final String? imagePath;
  final List<ThreadAttachment> attachments;
  final String transcript;
  final TranscriptState? transcriptState;

  String get title {
    if (content.trim().isNotEmpty) return content;
    if (transcript.trim().isNotEmpty) return transcript;
    return attachments.any(
          (attachment) => attachment.kind == AttachmentKind.voice,
        )
        ? 'Voice thought'
        : 'Photo thought';
  }

  String get searchableText =>
      [content, transcript, for (final note in notes) note.text].join(' ');

  /// When the thought was captured.
  final DateTime createdAt;
  final DateTime? editedAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final String embeddingVersion;
  final List<String> tags;
  final List<String> linkedIds;
  final bool archived;
  final bool pinned;
  final List<ThreadNote> notes;

  /// Snapshot of the device context at capture time. Empty for now.
  final Map<String, dynamic> contextAtCreation;

  /// Vector representation used for matching. Empty until embeddings land.
  final List<double> embedding;

  /// Whether the thread still belongs on the home list.
  final bool isActive;

  /// When the thread was last resurfaced by the app.
  final DateTime? lastSurfaced;
  final DateTime? snoozedUntil;

  /// How many times the thread has been resurfaced.
  final int surfaceCount;

  GhostThread copyWith({
    String? id,
    String? content,
    String? imagePath,
    List<ThreadAttachment>? attachments,
    String? transcript,
    TranscriptState? transcriptState,
    DateTime? createdAt,
    DateTime? editedAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    String? embeddingVersion,
    List<String>? tags,
    List<String>? linkedIds,
    bool? archived,
    bool? pinned,
    List<ThreadNote>? notes,
    Map<String, dynamic>? contextAtCreation,
    List<double>? embedding,
    bool? isActive,
    DateTime? lastSurfaced,
    DateTime? snoozedUntil,
    int? surfaceCount,
  }) {
    return GhostThread(
      id: id ?? this.id,
      content: content ?? this.content,
      imagePath: imagePath ?? this.imagePath,
      attachments: attachments ?? this.attachments,
      transcript: transcript ?? this.transcript,
      transcriptState: transcriptState ?? this.transcriptState,
      createdAt: createdAt ?? this.createdAt,
      editedAt: editedAt ?? this.editedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      embeddingVersion: embeddingVersion ?? this.embeddingVersion,
      tags: tags ?? this.tags,
      linkedIds: linkedIds ?? this.linkedIds,
      archived: archived ?? this.archived,
      pinned: pinned ?? this.pinned,
      notes: notes ?? this.notes,
      contextAtCreation: contextAtCreation ?? this.contextAtCreation,
      embedding: embedding ?? this.embedding,
      isActive: isActive ?? this.isActive,
      lastSurfaced: lastSurfaced ?? this.lastSurfaced,
      snoozedUntil: snoozedUntil ?? this.snoozedUntil,
      surfaceCount: surfaceCount ?? this.surfaceCount,
    );
  }

  GhostThread deleted(DateTime at) => GhostThread(
    id: id,
    content: '',
    createdAt: createdAt,
    updatedAt: at,
    deletedAt: at,
    isActive: false,
  );

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'content': content,
      'imagePath': imagePath,
      'attachments': attachments
          .map((attachment) => attachment.toMap())
          .toList(),
      'transcript': transcript,
      'transcriptState': transcriptState?.name,
      'createdAt': createdAt.toIso8601String(),
      'editedAt': editedAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'deletedAt': deletedAt?.toIso8601String(),
      'embeddingVersion': embeddingVersion,
      'tags': tags,
      'linkedIds': linkedIds,
      'archived': archived,
      'pinned': pinned,
      'notes': notes.map((note) => note.toMap()).toList(),
      'contextAtCreation': CoarsePlace.sanitize(contextAtCreation),
      'embedding': embedding,
      'isActive': isActive,
      'lastSurfaced': lastSurfaced?.toIso8601String(),
      'snoozedUntil': snoozedUntil?.toIso8601String(),
      'surfaceCount': surfaceCount,
    };
  }

  factory GhostThread.fromMap(Map<String, dynamic> map) {
    return GhostThread(
      id: map['id'] as String,
      content: map['content'] as String? ?? '',
      imagePath: map['imagePath'] as String?,
      attachments: [
        for (final raw in map['attachments'] as List? ?? const [])
          ThreadAttachment.fromMap(Map<String, dynamic>.from(raw as Map)),
      ],
      transcript: map['transcript'] as String? ?? '',
      transcriptState: TranscriptState.values
          .asNameMap()[map['transcriptState']],
      createdAt: DateTime.parse(map['createdAt'] as String),
      editedAt: DateTime.tryParse(map['editedAt'] as String? ?? ''),
      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? ''),
      deletedAt: DateTime.tryParse(map['deletedAt'] as String? ?? ''),
      embeddingVersion: map['embeddingVersion'] as String? ?? '',
      tags: (map['tags'] as List? ?? const [])
          .whereType<String>()
          .toSet()
          .toList(),
      linkedIds: (map['linkedIds'] as List? ?? const [])
          .whereType<String>()
          .toSet()
          .toList(),
      archived: map['archived'] as bool? ?? false,
      pinned: map['pinned'] as bool? ?? false,
      notes: [
        for (final note in map['notes'] as List? ?? const [])
          ThreadNote.fromMap(Map<String, dynamic>.from(note as Map)),
      ],
      contextAtCreation: CoarsePlace.sanitize(
        Map<String, dynamic>.from(
          map['contextAtCreation'] as Map? ?? const <String, dynamic>{},
        ),
      ),
      embedding:
          (map['embedding'] as List?)
              ?.map((value) => (value as num).toDouble())
              .toList(growable: false) ??
          const <double>[],
      isActive: map['isActive'] as bool? ?? true,
      lastSurfaced: map['lastSurfaced'] == null
          ? null
          : DateTime.parse(map['lastSurfaced'] as String),
      snoozedUntil: DateTime.tryParse(map['snoozedUntil'] as String? ?? ''),
      surfaceCount: map['surfaceCount'] as int? ?? 0,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory GhostThread.fromJson(String json) {
    return GhostThread.fromMap(jsonDecode(json) as Map<String, dynamic>);
  }
}
