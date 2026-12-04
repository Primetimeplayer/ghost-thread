import 'dart:math' as math;

import '../models/ghost_thread.dart';
import 'coarse_place.dart';
import 'context_service.dart';
import 'embedding_service.dart';

/// A ranked thread plus the parts that produced its score.
class ThreadMatch {
  const ThreadMatch({
    required this.thread,
    required this.score,
    required this.embeddingScore,
    required this.contextScore,
    required this.reasons,
  });

  final GhostThread thread;

  /// Combined relevance, 0..1.
  final double score;

  /// Content similarity, 0..1, or `null` when there was no query embedding.
  final double? embeddingScore;

  /// Ambient context similarity, 0..1, or `null` when nothing was comparable.
  final double? contextScore;

  /// Short human-readable explanations, e.g. `same weekday`.
  final List<String> reasons;
}

/// Ranks threads against the current moment.
///
/// Combines cosine similarity with time, battery, coarse place and device.
class MatchingService {
  MatchingService({this.embeddings = const EmbeddingService()});

  final EmbeddingProvider embeddings;

  static const double embeddingWeight = 0.65;
  static const double contextWeight = 0.35;

  /// Top [limit] active threads for the given [context] and optional
  /// [currentEmbedding], best first. Threads scoring 0 are dropped.
  List<ThreadMatch> rankThreads({
    required List<GhostThread> threads,
    required Map<String, dynamic> context,
    List<double> currentEmbedding = const <double>[],
    int limit = 5,
    Set<String> focusSources = const {},
  }) {
    final matches = <ThreadMatch>[];

    for (final thread in threads) {
      if (!thread.isActive || thread.archived) {
        continue;
      }

      final embeddingScore =
          focusSources.contains(thread.id) ||
              currentEmbedding.every((value) => value == 0) ||
              thread.embedding.every((value) => value == 0)
          ? null
          : embeddings
                .cosineSimilarity(currentEmbedding, thread.embedding)
                .clamp(0.0, 1.0)
                .toDouble();

      final contextResult = _scoreContext(context, thread.contextAtCreation);
      final score = _combine(embeddingScore, contextResult.score);
      if (score <= 0) {
        continue;
      }

      matches.add(
        ThreadMatch(
          thread: thread,
          score: score,
          embeddingScore: embeddingScore,
          contextScore: contextResult.score,
          reasons: [
            if ((embeddingScore ?? 0) >= 0.25) 'Similar to your focus',
            ...contextResult.reasons,
          ],
        ),
      );
    }

    matches.sort((a, b) => b.score.compareTo(a.score));
    return List<ThreadMatch>.unmodifiable(matches.take(limit));
  }

  ({double? score, List<String> reasons}) _scoreContext(
    Map<String, dynamic> current,
    Map<String, dynamic> saved,
  ) {
    var weighted = 0.0;
    var weight = 0.0;
    final reasons = <String>[];

    final hour = _asInt(current[ContextKeys.hour]);
    final savedHour = _asInt(saved[ContextKeys.hour]);
    if (hour != null && savedHour != null) {
      final difference = (hour - savedHour).abs();
      final distance = math.min(difference, 24 - difference);
      weighted += 0.4 * (1 - distance / 12);
      weight += 0.4;
      if (distance <= 1) {
        reasons.add('same time of day');
      }
    }

    final weekday = _asInt(current[ContextKeys.weekday]);
    final savedWeekday = _asInt(saved[ContextKeys.weekday]);
    if (weekday != null && savedWeekday != null) {
      weighted += 0.3 * (weekday == savedWeekday ? 1 : 0);
      weight += 0.3;
      if (weekday == savedWeekday) {
        reasons.add('same weekday');
      }
    }

    final battery = _asInt(current[ContextKeys.batteryLevel]);
    final savedBattery = _asInt(saved[ContextKeys.batteryLevel]);
    if (battery != null && savedBattery != null) {
      final gap = (battery - savedBattery).abs();
      weighted += 0.15 * (1 - gap / 100).clamp(0.0, 1.0);
      weight += 0.15;
      if (gap <= 15) {
        reasons.add('similar battery level');
      }
    }

    final place = CoarsePlace.sanitize(current)[ContextKeys.place] as String?;
    final savedPlace =
        CoarsePlace.sanitize(saved)[ContextKeys.place] as String?;
    if (place != null && savedPlace != null) {
      final distance = CoarsePlace.distanceKm(place, savedPlace);
      weighted += 0.15 * (1 - distance / 10).clamp(0.0, 1.0);
      weight += 0.15;
      if (distance <= 2) reasons.add('nearby area');
    }

    final platform = current[ContextKeys.platform];
    final savedPlatform = saved[ContextKeys.platform];
    if (platform is String && savedPlatform is String) {
      final model = current[ContextKeys.deviceModel];
      final savedModel = saved[ContextKeys.deviceModel];
      final sameModel = model is String && model == savedModel;
      final deviceScore = platform != savedPlatform
          ? 0.0
          : (sameModel ? 1.0 : 0.6);
      weighted += 0.2 * deviceScore;
      weight += 0.2;
      if (platform == savedPlatform) {
        reasons.add(sameModel ? 'same device model' : 'same platform');
      }
    }

    final batteryState = current[ContextKeys.batteryState];
    final savedState = saved[ContextKeys.batteryState];
    if (batteryState is String && savedState is String) {
      weighted += batteryState == savedState ? 0.1 : 0;
      weight += 0.1;
      if (batteryState == savedState && batteryState == 'charging') {
        reasons.add('charging again');
      }
    }

    final app = current[ContextKeys.activeApp];
    final savedApp = saved[ContextKeys.activeApp];
    if (app is String && savedApp is String) {
      weighted += app == savedApp ? 0.1 : 0;
      weight += 0.1;
      if (app == savedApp) reasons.add('Same active app');
    }

    if (weight == 0) {
      return (score: null, reasons: reasons);
    }
    return (score: (weighted / weight).clamp(0.0, 1.0), reasons: reasons);
  }

  static double _combine(double? embeddingScore, double? contextScore) {
    if (embeddingScore == null && contextScore == null) {
      return 0;
    }
    if (embeddingScore == null) {
      return contextScore!;
    }
    if (contextScore == null) {
      return embeddingScore;
    }
    return (embeddingScore * embeddingWeight + contextScore * contextWeight) /
        (embeddingWeight + contextWeight);
  }

  static int? _asInt(Object? value) => value is num ? value.toInt() : null;
}
