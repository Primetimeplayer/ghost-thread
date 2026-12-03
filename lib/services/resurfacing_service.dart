import '../models/app_settings.dart';
import 'context_service.dart';
import 'matching_service.dart';
import '../models/ghost_thread.dart';
import 'storage_service.dart';

/// Decides which thread is worth resurfacing right now.
///
/// Kept free of Flutter concerns so the rules stay easy to follow: quiet
/// hours, signal toggles, the sensitivity threshold, and one surface per
/// thread per day.
class ResurfacingService {
  ResurfacingService({
    required this.storage,
    required this.context,
    required this.matching,
  });

  final StorageService storage;
  final ContextService context;
  final MatchingService matching;

  /// Ranks active threads against the current moment.
  Future<List<ThreadMatch>> findRelevant({
    required AppSettings settings,
    int limit = 5,
    DateTime? now,
    bool refreshLocation = false,
  }) async {
    final threads = await storage.getActiveThreads();
    if (threads.isEmpty) {
      return const <ThreadMatch>[];
    }

    final moment = now ?? DateTime.now();
    final ambient = await context.captureContext(
      settings: settings,
      refreshLocation: refreshLocation,
    );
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
    return matching.rankThreads(
      threads: threads,
      context: ambient,
      currentEmbedding: text.isEmpty
          ? const []
          : matching.embeddings.embed(text),
      focusSources: recent.map((thread) => thread.id).toSet(),
      limit: limit,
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

  /// Resurfaces at most one thread, if it clears the sensitivity threshold.
  ///
  /// Returns the match that was surfaced, or `null` when nothing qualified.
  Future<ThreadMatch?> checkAndResurface({
    required AppSettings settings,
    DateTime? now,
    bool Function()? canDisplay,
  }) async {
    final moment = now ?? DateTime.now();
    if (settings.isQuietAt(moment)) {
      return null;
    }

    final matches = await findRelevant(
      settings: settings,
      now: moment,
      refreshLocation: true,
    );
    final startOfDay = DateTime(moment.year, moment.month, moment.day);

    for (final match in matches) {
      // Sorted best first, so the first thread under the threshold ends it.
      if (match.score < settings.matchSensitivity) {
        break;
      }

      final snoozedUntil = match.thread.snoozedUntil;
      if (snoozedUntil?.isAfter(moment) == true) continue;
      final lastSurfaced = match.thread.lastSurfaced;
      if (lastSurfaced != null && !lastSurfaced.isBefore(startOfDay)) {
        continue;
      }

      if (canDisplay?.call() == false) return null;
      await storage.mutateThread(
        match.thread.id,
        (thread) => thread.copyWith(
          lastSurfaced: moment,
          surfaceCount: thread.surfaceCount + 1,
        ),
      );
      return match;
    }

    return null;
  }

  /// Marks threads with no interaction for `autoKillAfterDays` as inactive.
  ///
  /// The last interaction is the most recent surface, falling back to the
  /// capture date (opens and edits are not tracked yet). Data stays in the
  /// export; only `isActive` changes. Returns how many threads were put to
  /// rest.
  Future<int> autoKillStale({required bool enabled, DateTime? now}) async {
    if (!enabled) {
      return 0;
    }

    final moment = now ?? DateTime.now();
    final cutoff = moment.subtract(
      const Duration(days: AppSettings.autoKillAfterDays),
    );

    var killed = 0;
    for (final thread in await storage.getActiveThreads()) {
      final lastInteraction = [
        thread.createdAt,
        ?thread.editedAt,
        ?thread.lastSurfaced,
      ].reduce((a, b) => a.isAfter(b) ? a : b);
      if (lastInteraction.isBefore(cutoff)) {
        await storage.updateThread(thread.copyWith(isActive: false));
        killed++;
      }
    }
    return killed;
  }
}
