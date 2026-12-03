import 'dart:math' as math;

import '../models/app_settings.dart';
import '../models/ghost_thread.dart';
import 'context_service.dart';

enum SurfaceOutcome { continued, killed, snoozed, ignored, dismissed }

enum SurfaceChannel { card, notification, widget }

enum SnoozePeriod {
  hour,
  tonight,
  tomorrow;

  DateTime until(DateTime now) {
    final evening = DateTime(now.year, now.month, now.day, 20);
    return switch (this) {
      hour => now.add(const Duration(hours: 1)),
      tonight => evening.isAfter(now) ? evening : tomorrow.until(now),
      tomorrow => DateTime(now.year, now.month, now.day + 1, 8),
    };
  }
}

class SurfaceEvent {
  const SurfaceEvent({
    required this.id,
    required this.threadId,
    required this.at,
    required this.channel,
    required this.context,
    required this.features,
    required this.score,
    this.outcome,
    this.finishedAt,
    this.snoozedUntil,
  });

  final String id;
  final String threadId;
  final DateTime at;
  final SurfaceChannel channel;
  final Map<String, dynamic> context;
  final Map<String, double> features;
  final double score;
  final SurfaceOutcome? outcome;
  final DateTime? finishedAt;
  final DateTime? snoozedUntil;

  SurfaceEvent complete(
    SurfaceOutcome result,
    DateTime moment, {
    DateTime? until,
  }) => SurfaceEvent(
    id: id,
    threadId: threadId,
    at: at,
    channel: channel,
    context: context,
    features: features,
    score: score,
    outcome: result,
    finishedAt: moment,
    snoozedUntil: until,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'threadId': threadId,
    'at': at.toIso8601String(),
    'channel': channel.name,
    'context': context,
    'features': features,
    'score': score,
    'outcome': outcome?.name,
    'finishedAt': finishedAt?.toIso8601String(),
    'snoozedUntil': snoozedUntil?.toIso8601String(),
  };

  factory SurfaceEvent.fromMap(Map<String, dynamic> map) => SurfaceEvent(
    id: map['id'] as String,
    threadId: map['threadId'] as String,
    at: DateTime.parse(map['at'] as String),
    channel: SurfaceChannel.values.byName(map['channel'] as String),
    context: Map<String, dynamic>.from(map['context'] as Map),
    features: (map['features'] as Map).map(
      (key, value) => MapEntry(key as String, (value as num).toDouble()),
    ),
    score: (map['score'] as num).toDouble(),
    outcome: map['outcome'] == null
        ? null
        : SurfaceOutcome.values.byName(map['outcome'] as String),
    finishedAt: DateTime.tryParse(map['finishedAt'] as String? ?? ''),
    snoozedUntil: DateTime.tryParse(map['snoozedUntil'] as String? ?? ''),
  );
}

/// A sparse logistic regression with bounded features and decaying SGD.
class ResurfaceLearner {
  ResurfaceLearner({Map<String, double>? weights, this.examples = 0})
    : weights = {...?weights};

  final Map<String, double> weights;
  int examples;

  double predict(Map<String, double> features) {
    var logit = weights['bias'] ?? 0;
    for (final feature in features.entries) {
      logit += (weights[feature.key] ?? 0) * feature.value;
    }
    return 1 / (1 + math.exp(-logit.clamp(-35, 35)));
  }

  void update(Map<String, double> features, SurfaceOutcome outcome) {
    final target = switch (outcome) {
      SurfaceOutcome.continued => 1.0,
      SurfaceOutcome.snoozed => 0.35,
      SurfaceOutcome.ignored => 0.2,
      SurfaceOutcome.dismissed => 0.1,
      SurfaceOutcome.killed => 0.0,
    };
    final change =
        (target - predict(features)) * 0.25 / math.sqrt(1 + examples / 50);
    weights['bias'] = ((weights['bias'] ?? 0) + change).clamp(-8, 8);
    for (final feature in features.entries) {
      weights.update(
        feature.key,
        (value) => (value * 0.999 + change * feature.value).clamp(-8, 8),
        ifAbsent: () => change * feature.value,
      );
    }
    examples++;
  }

  double combined(double rule, Map<String, double> features) {
    final learnedWeight = 0.8 * (examples / 50).clamp(0, 1);
    return (1 - learnedWeight) * rule + learnedWeight * predict(features);
  }

  List<String> explanations(Map<String, double> features) {
    final positive =
        features.entries
            .map(
              (feature) => (
                key: feature.key,
                strength: (weights[feature.key] ?? 0) * feature.value,
              ),
            )
            .where((feature) => feature.strength > 0.03)
            .toList()
          ..sort((a, b) => b.strength.compareTo(a.strength));
    return positive
        .map((feature) => _label(feature.key))
        .toSet()
        .take(3)
        .toList();
  }

  static Map<String, double> features(
    GhostThread thread,
    Map<String, dynamic> context,
    DateTime now,
    double? similarity,
  ) {
    final hour = context[ContextKeys.hour];
    final weekday = context[ContextKeys.weekday];
    final battery = context[ContextKeys.batteryLevel];
    final state = context[ContextKeys.batteryState];
    final place = context[ContextKeys.place];
    final device = context[ContextKeys.platform];
    final model = context[ContextKeys.deviceModel];
    return {
      if (hour is int) 'hour:${hour ~/ 4}': 1,
      if (weekday is int) 'weekday:$weekday': 1,
      if (battery is int) 'battery:${(battery ~/ 25).clamp(0, 3)}': 1,
      if (state is String) 'power:$state': 1,
      if (place is String) 'place:$place': 1,
      if (device is String) 'device:$device': 1,
      if (model is String) 'model:$model': 1,
      'age': (now.difference(thread.createdAt).inHours / (24 * 30)).clamp(0, 1),
      'surfaceCount': (thread.surfaceCount / 10).clamp(0, 1),
      'similarity': ?similarity,
    };
  }

  static String _label(String key) => switch (key.split(':').first) {
    'hour' => 'Time of day',
    'weekday' => 'Day of the week',
    'battery' => 'Battery level',
    'power' => 'Charging state',
    'place' => 'Approximate place',
    'device' || 'model' => 'Device context',
    'age' => 'Age of this thought',
    'surfaceCount' => 'Previous resurfacing',
    _ => 'Similarity to your focus',
  };
}

class LearningJournal {
  LearningJournal({List<SurfaceEvent>? events, ResurfaceLearner? learner})
    : events = [...?events],
      learner = learner ?? ResurfaceLearner();

  final List<SurfaceEvent> events;
  final ResurfaceLearner learner;

  void expire(DateTime now, {required bool learn}) {
    for (var index = 0; index < events.length; index++) {
      final deadline = events[index].at.add(const Duration(hours: 24));
      if (events[index].outcome == null && !deadline.isAfter(now)) {
        complete(index, SurfaceOutcome.ignored, deadline, learn: learn);
      }
    }
  }

  void complete(
    int index,
    SurfaceOutcome outcome,
    DateTime at, {
    DateTime? until,
    required bool learn,
  }) {
    final event = events[index];
    if (event.outcome != null) return;
    events[index] = event.complete(outcome, at, until: until);
    if (learn) learner.update(event.features, outcome);
  }

  Map<String, dynamic> toMap() => {
    'events': events.map((event) => event.toMap()).toList(),
    'weights': learner.weights,
    'examples': learner.examples,
  };

  factory LearningJournal.fromMap(Map<String, dynamic> map) => LearningJournal(
    events: [
      for (final event in map['events'] as List)
        SurfaceEvent.fromMap(Map<String, dynamic>.from(event as Map)),
    ],
    learner: ResurfaceLearner(
      weights: (map['weights'] as Map).map(
        (key, value) => MapEntry(key as String, (value as num).toDouble()),
      ),
      examples: map['examples'] as int,
    ),
  );
}

abstract final class ResurfaceRules {
  static const minimumSpacing = Duration(hours: 2);
  static const maxFatigue = Duration(days: 7);

  static bool canNotify(
    Iterable<SurfaceEvent> events,
    DateTime now,
    AppSettings settings,
  ) {
    if (settings.isQuietAt(now)) return false;
    final startOfDay = DateTime(now.year, now.month, now.day);
    var dailyCount = 0;
    for (final event in events) {
      if (event.channel != SurfaceChannel.notification) continue;
      if (now.difference(event.at) < minimumSpacing) return false;
      if (!event.at.isBefore(startOfDay)) dailyCount++;
    }
    return dailyCount < settings.dailyNotificationLimit;
  }

  static bool eligible(
    GhostThread thread,
    Iterable<SurfaceEvent> events,
    DateTime now,
  ) {
    if (!thread.isActive || thread.snoozedUntil?.isAfter(now) == true) {
      return false;
    }
    final surfaced = thread.lastSurfaced;
    if (surfaced != null && now.difference(surfaced) < minimumSpacing) {
      return false;
    }
    final relevant = events
        .where((event) => event.threadId == thread.id)
        .toList();
    if (relevant.any(
      (event) =>
          event.outcome == null || event.outcome == SurfaceOutcome.killed,
    )) {
      return false;
    }
    if (relevant.isEmpty) return true;
    final latest = relevant.last;
    if (latest.snoozedUntil?.isAfter(now) == true) return false;
    final count = relevant.reversed
        .takeWhile(
          (event) =>
              event.outcome == SurfaceOutcome.ignored ||
              event.outcome == SurfaceOutcome.snoozed,
        )
        .length;
    if (count == 0) return true;
    final backoff = Duration(
      hours: math.min(maxFatigue.inHours, 1 << (count - 1).clamp(0, 8)),
    );
    return !latest.finishedAt!.add(backoff).isAfter(now);
  }
}
