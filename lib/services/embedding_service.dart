import 'dart:math' as math;

abstract interface class EmbeddingProvider {
  String get version;
  List<double> embed(String text);
  double cosineSimilarity(List<double> a, List<double> b);
}

/// Deterministic, bundled signed hashing with L2 normalization.
class EmbeddingService implements EmbeddingProvider {
  const EmbeddingService();

  @override
  String get version => 'hash-v1';

  /// Length of every embedding produced by [embed].
  static const int dimensions = 384;

  static final RegExp _tokenPattern = RegExp(r"[a-z0-9']+");

  /// Produces a unit-length embedding for [text].
  @override
  List<double> embed(String text) {
    final vector = List<double>.filled(dimensions, 0);

    for (final token in _tokenize(text)) {
      final hash = _fnv1a(token);
      final bucket = hash % dimensions;
      // Signed hashing keeps unrelated collisions from all reinforcing each
      // other.
      final sign = (hash & 0x100) == 0 ? 1.0 : -1.0;
      vector[bucket] += sign;
    }

    final norm = _norm(vector);
    if (norm == 0) {
      return vector;
    }

    for (var i = 0; i < vector.length; i++) {
      vector[i] /= norm;
    }
    return vector;
  }

  /// Cosine similarity between [a] and [b], in the range -1..1.
  ///
  /// Returns 0 when either vector is empty or all zeros, which is what threads
  /// captured before embeddings existed still hold.
  @override
  double cosineSimilarity(List<double> a, List<double> b) {
    final length = a.length;
    if (length == 0 || length != b.length) {
      return 0;
    }

    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }

    if (normA == 0 || normB == 0) {
      return 0;
    }
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }

  static double _norm(List<double> vector) {
    var sum = 0.0;
    for (final value in vector) {
      sum += value * value;
    }
    return math.sqrt(sum);
  }

  static Iterable<String> _tokenize(String text) {
    return _tokenPattern
        .allMatches(text.toLowerCase())
        .map((match) => match.group(0)!)
        .where((token) => token.length > 1);
  }

  static int _fnv1a(String token) {
    var hash = 0x811c9dc5;
    for (final unit in token.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}
