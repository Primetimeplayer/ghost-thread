import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/app_settings.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/services/coarse_place.dart';
import 'package:ghost_thread/services/embedding_service.dart';
import 'package:ghost_thread/services/matching_service.dart';
import 'package:ghost_thread/services/resurfacing_service.dart';

void main() {
  final now = DateTime(2026, 9, 3, 10);
  final matcher = MatchingService();
  const embeddings = EmbeddingService();

  GhostThread thread(
    String id, {
    Map<String, dynamic> signals = const {},
    String text = '',
    bool active = true,
  }) => GhostThread(
    id: id,
    content: text,
    createdAt: now,
    contextAtCreation: signals,
    embedding: embeddings.embed(text),
    isActive: active,
  );

  test('device arguments affect the score and explain the result', () {
    final matches = matcher.rankThreads(
      threads: [
        thread('desktop', signals: {'platform': 'linux'}),
        thread(
          'phone',
          signals: {'platform': 'android', 'deviceModel': 'Pixel'},
        ),
      ],
      context: {'platform': 'android', 'deviceModel': 'Pixel'},
    );
    expect(matches.map((match) => match.thread.id), ['phone']);
    expect(matches.single.reasons, contains('same device model'));
  });

  test('matches close times across midnight and sanitizes locations', () {
    final matches = matcher.rankThreads(
      threads: [
        thread(
          'late',
          signals: {'hour': 23, 'latitude': 37.77, 'longitude': -122.41},
        ),
      ],
      context: {'hour': 0, 'geohash': CoarsePlace.encode(37.77, -122.41)},
    );
    expect(
      matches.single.reasons,
      containsAll(['same time of day', 'nearby area']),
    );
  });

  test(
    'embedding alone can rank a thread, while a killed thread stays excluded',
    () {
      final matches = matcher.rankThreads(
        threads: [
          thread('active', text: 'coffee'),
          thread('killed', text: 'coffee', active: false),
        ],
        context: {},
        currentEmbedding: embeddings.embed('coffee'),
      );
      expect(matches.single.thread.id, 'active');
      expect(matches.single.score, closeTo(1, 0.0001));
    },
  );

  test('recent focus uses time of edit and ignores stale captures', () {
    final stale = thread(
      'stale',
      text: 'an old thought',
    ).copyWith(createdAt: now.subtract(const Duration(days: 3)));
    final edited = stale.copyWith(
      id: 'edited',
      editedAt: now.subtract(const Duration(minutes: 15)),
    );
    expect(ResurfacingService.recentFocus([stale, edited], now), [edited]);
  });

  test('quiet hours wrap midnight and exclude the end', () {
    const settings = AppSettings();
    for (final time in [
      DateTime(2026, 9, 3, 22),
      DateTime(2026, 9, 4, 6, 59),
    ]) {
      expect(settings.isQuietAt(time), isTrue);
    }
    expect(settings.isQuietAt(DateTime(2026, 9, 4, 7)), isFalse);
    expect(settings.isQuietAt(DateTime(2026, 9, 3, 21, 59)), isFalse);
  });

  test('quiet hours can run during the day or be disabled', () {
    const settings = AppSettings(
      quietStartMinutes: 9 * 60,
      quietEndMinutes: 11 * 60,
    );
    expect(settings.isQuietAt(now), isTrue);
    expect(settings.copyWith(quietEndMinutes: 9 * 60).isQuietAt(now), isFalse);
  });

  test('coarse geohash handles antimeridian and rejects invalid fixes', () {
    expect(CoarsePlace.encode(200, 0), isNull);
    expect(CoarsePlace.encode(0, double.nan), isNull);
    final east = CoarsePlace.encode(0, 179.9999)!;
    final west = CoarsePlace.encode(0, -179.9999)!;
    expect(CoarsePlace.distanceKm(east, west), lessThan(2));
  });
}
