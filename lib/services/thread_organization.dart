import '../models/ghost_thread.dart';
import 'embedding_service.dart';

abstract final class ThreadOrganization {
  static const linkThreshold = 0.47;
  static const _stopWords = {
    'about',
    'after',
    'again',
    'also',
    'because',
    'been',
    'before',
    'could',
    'from',
    'have',
    'into',
    'just',
    'like',
    'more',
    'need',
    'only',
    'some',
    'than',
    'that',
    'them',
    'then',
    'there',
    'these',
    'they',
    'this',
    'those',
    'time',
    'want',
    'what',
    'when',
    'where',
    'which',
    'will',
    'with',
    'would',
    'your',
  };

  static String? normalizeTag(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^#'), '').toLowerCase();
    return RegExp(
          r'^[\p{L}\p{N}][\p{L}\p{N}_ -]{0,31}$',
          unicode: true,
        ).hasMatch(cleaned)
        ? cleaned.replaceAll(RegExp(' +'), '-')
        : null;
  }

  static List<String> suggestTags(
    GhostThread thread,
    Iterable<GhostThread> library,
  ) {
    final word = RegExp(r'[\p{L}][\p{L}\p{N}]{3,30}', unicode: true);
    Iterable<String> tokenize(String text) =>
        word.allMatches(text.toLowerCase()).map((value) => value.group(0)!);
    final counts = <String, int>{};
    for (final thought in library) {
      for (final token in tokenize(thought.searchableText).toSet()) {
        counts.update(token, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final candidates =
        tokenize(thread.searchableText)
            .toSet()
            .where(
              (token) =>
                  !_stopWords.contains(token) &&
                  !thread.tags.contains(token) &&
                  (counts[token] ?? 0) > 1,
            )
            .toList()
          ..sort((a, b) {
            final order = counts[b]!.compareTo(counts[a]!);
            return order == 0 ? a.compareTo(b) : order;
          });
    return candidates.take(5).toList();
  }

  static List<GhostThread> suggestLinks(
    GhostThread source,
    Iterable<GhostThread> library,
    EmbeddingProvider embeddings,
  ) {
    final ranked = [
      for (final target in library)
        if (target.id != source.id &&
            target.isActive &&
            !source.linkedIds.contains(target.id) &&
            (source.embeddingVersion.isEmpty ||
                target.embeddingVersion.isEmpty ||
                source.embeddingVersion == target.embeddingVersion))
          (
            thread: target,
            score: embeddings.cosineSimilarity(
              source.embedding,
              target.embedding,
            ),
          ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return ranked
        .where((item) => item.score >= linkThreshold)
        .take(3)
        .map((item) => item.thread)
        .toList();
  }
}
