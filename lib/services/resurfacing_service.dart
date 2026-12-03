import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/app_settings.dart';
import '../models/ghost_thread.dart';
import 'context_service.dart';
import 'matching_service.dart';
import 'private_store.dart';
import 'resurface_learning.dart';
import 'storage_service.dart';

class SurfaceDelivery {
  const SurfaceDelivery(this.match, this.event);
  final ThreadMatch match;
  final SurfaceEvent event;
}

class ResurfacingService {
  ResurfacingService({
    required this.storage,
    required this.context,
    required this.matching,
  });

  final StorageService storage;
  final ContextService context;
  final MatchingService matching;

  static const _journalKey = 'journal';
  static const _foregroundKey = 'foreground';
  static const foregroundLease = Duration(seconds: 90);

  Future<void> setForeground(bool active) => storage.metadata(
    (box) => active
        ? box.put(_foregroundKey, DateTime.now().toIso8601String())
        : box.delete(_foregroundKey),
  );

  Future<bool> hasForeground(DateTime now) => storage.metadata(
    (box) async => _foregroundReading(box.get(_foregroundKey), now),
  );

  static bool _foregroundReading(Object? raw, DateTime now) {
    final at = DateTime.tryParse(raw is String ? raw : '');
    return at != null &&
        !at.isAfter(now) &&
        now.difference(at) < foregroundLease;
  }

  Future<List<ThreadMatch>> findRelevant({
    required AppSettings settings,
    int limit = 5,
    DateTime? now,
    bool refreshLocation = false,
    Map<String, dynamic>? template,
  }) async {
    final moment = now ?? DateTime.now();
    final threads = await storage.getActiveThreads();
    if (threads.isEmpty) return [];
    final ambient =
        template ??
        await context.captureContext(
          settings: settings,
          refreshLocation: refreshLocation,
        );
    final model = await storage.store.transaction((db) async {
      final box = await db.box<String>(PrivateStore.learning);
      return _read(box.get(_journalKey)).learner;
    });
    return _rank(
      threads,
      ambient,
      settings,
      moment,
      model,
    ).take(limit).toList();
  }

  List<ThreadMatch> _rank(
    List<GhostThread> threads,
    Map<String, dynamic> ambient,
    AppSettings settings,
    DateTime moment,
    ResurfaceLearner model,
  ) {
    final focus = settings.focusText.trim();
    final recent = focus.isEmpty
        ? recentFocus(threads, moment)
        : const <GhostThread>[];
    final text = focus.isNotEmpty
        ? focus
        : recent
              .map(
                (thread) => [
                  thread.content,
                  if (thread.notes.isNotEmpty) thread.notes.last.text,
                ].join(' '),
              )
              .join(' ');
    final matches = matching.rankThreads(
      threads: threads,
      context: ambient,
      limit: threads.length,
      currentEmbedding: text.isEmpty
          ? const []
          : matching.embeddings.embed(text),
      focusSources: recent.map((thread) => thread.id).toSet(),
    );
    if (!settings.learnResurfacing || model.examples == 0) return matches;
    return [
      for (final match in matches) _combine(match, ambient, moment, model),
    ]..sort((a, b) => b.score.compareTo(a.score));
  }

  static ThreadMatch _combine(
    ThreadMatch match,
    Map<String, dynamic> ambient,
    DateTime moment,
    ResurfaceLearner model,
  ) {
    final features = ResurfaceLearner.features(
      match.thread,
      ambient,
      moment,
      match.embeddingScore,
    );
    return ThreadMatch(
      thread: match.thread,
      score: model.combined(match.score, features),
      embeddingScore: match.embeddingScore,
      contextScore: match.contextScore,
      reasons: {
        ...model.explanations(features),
        ...match.reasons,
      }.take(4).toList(),
    );
  }

  static List<GhostThread> recentFocus(
    List<GhostThread> threads,
    DateTime moment,
  ) {
    final cutoff = moment.subtract(const Duration(hours: 24));
    final recent =
        threads.where((thread) {
          final edited = thread.editedAt ?? thread.createdAt;
          return !edited.isAfter(moment) &&
              edited.isAfter(cutoff) &&
              (thread.content.isNotEmpty || thread.notes.isNotEmpty);
        }).toList()..sort(
          (a, b) =>
              (b.editedAt ?? b.createdAt).compareTo(a.editedAt ?? a.createdAt),
        );
    return recent.take(3).toList();
  }

  /// Reserves one delivery so simultaneous launch, resume and background runs
  /// share the same cooldown. The caller cancels an undeliverable reservation.
  Future<SurfaceDelivery?> checkAndResurface({
    required AppSettings settings,
    SurfaceChannel channel = SurfaceChannel.card,
    DateTime? now,
    bool Function()? canDisplay,
  }) async {
    final moment = now ?? DateTime.now();
    if (!settings.resurface || settings.isQuietAt(moment)) return null;
    final background = channel == SurfaceChannel.notification;
    if (background &&
        (!settings.backgroundResurfacing || await hasForeground(moment))) {
      return null;
    }
    final ambient = await context.captureContext(
      settings: settings,
      refreshLocation: !background,
    );
    return storage.store.transaction((db) async {
      if (canDisplay?.call() == false) return null;
      if (background) {
        final metadata = await db.box<dynamic>(PrivateStore.meta);
        if (_foregroundReading(metadata.get(_foregroundKey), moment)) {
          return null;
        }
      }
      final learning = await db.box<String>(PrivateStore.learning);
      final journal = _read(learning.get(_journalKey))
        ..expire(moment, learn: settings.learnResurfacing);
      final threads = await db.box<String>(PrivateStore.threads);
      final active = threads.values
          .map(GhostThread.fromJson)
          .where((thread) => thread.isActive)
          .toList();
      final matches = _rank(active, ambient, settings, moment, journal.learner);
      if (!background ||
          ResurfaceRules.canNotify(journal.events, moment, settings)) {
        for (final match in matches) {
          if (match.score < settings.matchSensitivity) break;
          final thread = match.thread;
          if (!ResurfaceRules.eligible(thread, journal.events, moment)) {
            continue;
          }
          final event = SurfaceEvent(
            id: const Uuid().v4(),
            threadId: thread.id,
            at: moment,
            channel: channel,
            context: ambient,
            score: match.score,
            features: ResurfaceLearner.features(
              thread,
              ambient,
              moment,
              match.embeddingScore,
            ),
          );
          journal.events.add(event);
          await learning.put(_journalKey, jsonEncode(journal.toMap()));
          await threads.put(
            thread.id,
            thread
                .copyWith(
                  lastSurfaced: moment,
                  surfaceCount: thread.surfaceCount + 1,
                )
                .toJson(),
          );
          return SurfaceDelivery(match, event);
        }
      }
      await learning.put(_journalKey, jsonEncode(journal.toMap()));
      return null;
    });
  }

  Future<void> cancelDelivery(SurfaceDelivery delivery) =>
      storage.store.transaction((db) async {
        final learning = await db.box<String>(PrivateStore.learning);
        final journal = _read(learning.get(_journalKey));
        journal.events.removeWhere(
          (event) => event.id == delivery.event.id && event.outcome == null,
        );
        await learning.put(_journalKey, jsonEncode(journal.toMap()));
        final threads = await db.box<String>(PrivateStore.threads);
        final raw = threads.get(delivery.event.threadId);
        if (raw == null) return;
        final thread = GhostThread.fromJson(raw);
        if (thread.lastSurfaced == delivery.event.at) {
          final original = delivery.match.thread;
          final map = thread.toMap()
            ..['lastSurfaced'] = original.lastSurfaced?.toIso8601String()
            ..['surfaceCount'] = original.surfaceCount;
          await threads.put(thread.id, jsonEncode(map));
        }
      });

  Future<void> recordOutcome({
    required String threadId,
    required SurfaceOutcome outcome,
    required AppSettings settings,
    String? eventId,
    SnoozePeriod snooze = SnoozePeriod.hour,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final ambient = eventId == null
        ? await context.captureContext(settings: settings)
        : const <String, dynamic>{};
    await storage.store.transaction((db) async {
      final learning = await db.box<String>(PrivateStore.learning);
      final journal = _read(learning.get(_journalKey))
        ..expire(at, learn: settings.learnResurfacing);
      final threads = await db.box<String>(PrivateStore.threads);
      final raw = threads.get(threadId);
      if (raw == null) return;
      final thread = GhostThread.fromJson(raw);
      var index = journal.events.lastIndexWhere(
        (event) =>
            event.threadId == threadId &&
            (eventId == null || event.id == eventId),
      );
      if (index >= 0 && journal.events[index].outcome != null) {
        if (eventId != null &&
            journal.events[index].outcome != SurfaceOutcome.ignored) {
          return;
        }
        index = -1;
      }
      if (index < 0) {
        if (!thread.isActive) return;
        journal.events.add(
          SurfaceEvent(
            id: const Uuid().v4(),
            threadId: threadId,
            at: at,
            channel: SurfaceChannel.widget,
            context: ambient,
            score: 0,
            features: ResurfaceLearner.features(thread, ambient, at, null),
          ),
        );
        index = journal.events.length - 1;
      }
      final until = outcome == SurfaceOutcome.snoozed ? snooze.until(at) : null;
      if (outcome == SurfaceOutcome.killed || until != null) {
        await threads.put(
          threadId,
          thread
              .copyWith(
                isActive: outcome == SurfaceOutcome.killed
                    ? false
                    : thread.isActive,
                snoozedUntil: until,
              )
              .toJson(),
        );
      }
      journal.complete(
        index,
        outcome,
        at,
        until: until,
        learn: settings.learnResurfacing,
      );
      await learning.put(_journalKey, jsonEncode(journal.toMap()));
    });
  }

  Future<void> resetLearning() => storage.store.transaction((db) async {
    final learning = await db.box<String>(PrivateStore.learning);
    final old = _read(learning.get(_journalKey));
    await learning.put(
      _journalKey,
      jsonEncode(LearningJournal(events: old.events).toMap()),
    );
  });

  static LearningJournal _read(String? saved) => saved == null
      ? LearningJournal()
      : LearningJournal.fromMap(jsonDecode(saved) as Map<String, dynamic>);

  Future<int> autoKillStale({required bool enabled, DateTime? now}) async {
    if (!enabled) return 0;
    final cutoff = (now ?? DateTime.now()).subtract(
      const Duration(days: AppSettings.autoKillAfterDays),
    );
    return storage.threads((box) async {
      final changes = <String, String>{};
      for (final thread in box.values.map(GhostThread.fromJson)) {
        if (!thread.isActive) continue;
        final mostRecent = [
          thread.createdAt,
          ?thread.editedAt,
          ?thread.lastSurfaced,
        ].reduce((a, b) => a.isAfter(b) ? a : b);
        if (mostRecent.isBefore(cutoff)) {
          changes[thread.id] = thread.copyWith(isActive: false).toJson();
        }
      }
      await box.putAll(changes);
      return changes.length;
    });
  }
}
