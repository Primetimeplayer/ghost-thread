import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/app_settings.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/services/resurface_learning.dart';

void main() {
  final noon = DateTime(2026, 9, 3, 12);
  final thread = GhostThread(
    id: 'thread',
    content: 'unfinished',
    createdAt: noon,
  );
  SurfaceEvent event(
    DateTime at, {
    SurfaceOutcome? outcome,
    SurfaceChannel channel = SurfaceChannel.notification,
  }) => SurfaceEvent(
    id: at.toIso8601String(),
    threadId: thread.id,
    at: at,
    channel: channel,
    context: {},
    features: const {'day': 1},
    score: 0.8,
    outcome: outcome,
    finishedAt: outcome == null ? null : at,
  );

  test('SGD learns contrasting context signals on synthetic data', () {
    final learner = ResurfaceLearner();
    const desk = {'desk': 1.0, 'similarity': 0.7};
    const commute = {'commute': 1.0, 'similarity': 0.1};
    expect(learner.combined(0.7, desk), 0.7);
    for (var index = 0; index < 150; index++) {
      learner.update(desk, SurfaceOutcome.continued);
      learner.update(commute, SurfaceOutcome.killed);
    }
    expect(learner.predict(desk), greaterThan(0.9));
    expect(learner.predict(commute), lessThan(0.1));
    expect(
      learner.combined(0.5, desk) - learner.combined(0.5, commute),
      greaterThan(0.65),
    );
  });

  test('unanswered deliveries expire after 24 hours and train once', () {
    final journal = LearningJournal(events: [event(noon)]);
    journal.expire(
      noon.add(const Duration(hours: 23, minutes: 59)),
      learn: true,
    );
    expect(journal.events.single.outcome, isNull);
    journal.expire(noon.add(const Duration(hours: 24)), learn: true);
    journal.expire(noon.add(const Duration(hours: 30)), learn: true);
    expect(journal.events.single.outcome, SurfaceOutcome.ignored);
    expect(journal.learner.examples, 1);
    final restored = LearningJournal.fromMap(journal.toMap());
    expect(restored.events.single.outcome, SurfaceOutcome.ignored);
    expect(restored.learner.weights, journal.learner.weights);
  });

  test('ignores and snoozes double per-thread backoff until Continue', () {
    final earlier = noon.subtract(const Duration(days: 1));
    final events = [
      event(
        earlier.subtract(const Duration(hours: 1)),
        outcome: SurfaceOutcome.ignored,
      ),
      event(earlier, outcome: SurfaceOutcome.snoozed),
      event(noon, outcome: SurfaceOutcome.ignored),
    ];
    expect(
      ResurfaceRules.eligible(
        thread,
        events,
        noon.add(const Duration(hours: 3)),
      ),
      isFalse,
    );
    expect(
      ResurfaceRules.eligible(
        thread,
        events,
        noon.add(const Duration(hours: 4)),
      ),
      isTrue,
    );
    events.add(event(noon, outcome: SurfaceOutcome.continued));
    expect(ResurfaceRules.eligible(thread, events, noon), isTrue);
    expect(
      ResurfaceRules.eligible(thread.copyWith(isActive: false), events, noon),
      isFalse,
    );
  });

  test('pending, killed and explicit snoozes block a thread', () {
    expect(ResurfaceRules.eligible(thread, [event(noon)], noon), isFalse);
    expect(
      ResurfaceRules.eligible(thread, [
        event(noon, outcome: SurfaceOutcome.killed),
      ], noon),
      isFalse,
    );
    final later = SnoozePeriod.tomorrow.until(noon);
    expect(later, DateTime(2026, 9, 4, 8));
    expect(
      ResurfaceRules.eligible(thread.copyWith(snoozedUntil: later), [], noon),
      isFalse,
    );
  });

  test('daily notification limits, two-hour spacing, and quiet hours are independent', () {
    const settings = AppSettings(dailyNotificationLimit: 2);
    final events = [
      event(noon.subtract(const Duration(hours: 3))),
      event(noon),
    ];
    expect(
      ResurfaceRules.canNotify(
        events,
        noon.add(const Duration(hours: 3)),
        settings,
      ),
      isFalse,
    );
    expect(
      ResurfaceRules.canNotify(
        [events.last],
        noon.add(const Duration(hours: 1, minutes: 59)),
        settings,
      ),
      isFalse,
    );
    expect(
      ResurfaceRules.canNotify(
        [events.last],
        noon.add(const Duration(hours: 2)),
        settings,
      ),
      isTrue,
    );
    expect(
      ResurfaceRules.canNotify(
        [event(noon, channel: SurfaceChannel.card)],
        noon,
        settings,
      ),
      isTrue,
    );
    expect(
      ResurfaceRules.canNotify([], DateTime(2026, 9, 3, 23), settings),
      isFalse,
    );
    expect(
      ResurfaceRules.canNotify(events, DateTime(2026, 9, 4, 9), settings),
      isTrue,
    );
  });

  test('turning off learning still records the user response', () {
    final journal = LearningJournal(events: [event(noon)]);
    journal.complete(0, SurfaceOutcome.continued, noon, learn: false);
    expect(journal.events.single.outcome, SurfaceOutcome.continued);
    expect(journal.learner.examples, 0);
  });
}
