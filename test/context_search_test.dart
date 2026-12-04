import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/services/context_search.dart';
import 'package:ghost_thread/services/embedding_service.dart';

void main() {
  final now = DateTime(2026, 9, 3, 10); // Thursday.
  DateTime day(int offset, [int hour = 0]) =>
      DateTime(2026, 9, 3 + offset, hour);
  final cases = <String, (DateTime, DateTime, String)>{
    'today': (day(0), day(1), ''),
    'yesterday': (day(-1), day(0), ''),
    'ideas yesterday': (day(-1), day(0), 'ideas'),
    'this morning': (day(0), day(0, 12), ''),
    'coffee this afternoon': (day(0, 12), day(0, 18), 'coffee'),
    'this evening groceries': (day(0, 18), day(1), 'groceries'),
    'yesterday morning': (day(-1), day(-1, 12), ''),
    'yesterday afternoon': (day(-1, 12), day(-1, 18), ''),
    'yesterday evening': (day(-1, 18), day(0), ''),
    'last night': (day(-1, 18), day(0, 6), ''),
    'last week': (day(-10), day(-3), ''),
    'this week': (day(-3), day(4), ''),
    'past week': (day(-6), day(1), ''),
    'last month': (DateTime(2026, 8), DateTime(2026, 9), ''),
    'this month': (DateTime(2026, 9), DateTime(2026, 10), ''),
    'last 3 days': (day(-2), day(1), ''),
    'past 1 day': (day(0), day(1), ''),
    'on monday': (day(-3), day(-2), ''),
    'on Thursday': (day(0), day(1), ''),
    'last Thursday': (day(-7), day(-6), ''),
    'on sunday next step': (day(-4), day(-3), 'next step'),
    'yesterday near the coffee shop': (day(-1), day(0), ''),
    'near the coffee shop last week': (day(-10), day(-3), ''),
  };
  const places = {'9q8yyk': 'Coffee Shop', '9q8yyg': 'Coffee Shop East'};
  for (final entry in cases.entries) {
    test('parses ${entry.key}', () {
      final result = ContextSearch.parse(entry.key, now: now, places: places);
      expect(result.range?.start, entry.value.$1);
      expect(result.range?.end, entry.value.$2);
      expect(result.text, entry.value.$3);
      if (entry.key.contains('coffee shop')) {
        expect(result.nearPlaces, ['9q8yyk']);
      }
    });
  }

  test('combines context conditions with ranked text', () {
    final query = ContextSearch.parse(
      'plan on my laptop when charging yesterday',
      now: now,
    );
    expect(query.text, 'plan');
    expect(query.device, 'laptop');
    expect(query.charging, isTrue);
    final matched = GhostThread(
      id: 'a',
      content: 'plan the trip',
      createdAt: day(-1, 9),
      contextAtCreation: {'platform': 'linux', 'batteryState': 'charging'},
    );
    final other = matched.copyWith(
      id: 'b',
      contextAtCreation: {'platform': 'android', 'batteryState': 'charging'},
    );
    expect(
      ContextSearch.rank(
        [matched, other],
        query,
        const EmbeddingService(),
      ).map((value) => value.id),
      ['a'],
    );
  });

  test('on battery only matches a recorded discharging state', () {
    final query = ContextSearch.parse('on battery', now: now);
    final base = GhostThread(id: 'a', content: '', createdAt: now);
    expect(query.charging, isFalse);
    expect(query.accepts(base), isFalse);
    expect(
      query.accepts(
        base.copyWith(contextAtCreation: {'batteryState': 'discharging'}),
      ),
      isTrue,
    );
  });

  test(
    'nearby label prefers longest match and regex characters are literal',
    () {
      final query = ContextSearch.parse(
        'near Coffee Shop East',
        now: now,
        places: places,
      );
      expect(query.nearPlaces, ['9q8yyg']);
      expect(
        ContextSearch.parse(
          'near Desk (Home)',
          now: now,
          places: {'9q8yyk': 'Desk (Home)'},
        ).text,
        isEmpty,
      );
    },
  );

  test('ordinary text and unknown places stay searchable', () {
    final query = ContextSearch.parse(
      'Coffee near oak park',
      now: now,
      places: places,
    );
    expect(query.text, 'coffee near oak park');
    expect(query.nearPlaces, isEmpty);
    expect(query.range, isNull);
  });
}
