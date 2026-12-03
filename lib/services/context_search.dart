import '../models/ghost_thread.dart';
import 'coarse_place.dart';
import 'context_service.dart';
import 'embedding_service.dart';

class TimeRange {
  const TimeRange(this.start, this.end);
  final DateTime start;
  final DateTime end;
  bool contains(DateTime time) => !time.isBefore(start) && time.isBefore(end);
}

class ContextQuery {
  const ContextQuery({
    required this.text,
    this.range,
    this.charging,
    this.device,
    this.nearPlaces = const [],
  });
  final String text;
  final TimeRange? range;
  final bool? charging;
  final String? device;
  final List<String> nearPlaces;

  bool accepts(GhostThread thread) {
    final context = thread.contextAtCreation;
    if (range?.contains(thread.createdAt) == false) return false;
    if (charging != null) {
      final power = context[ContextKeys.batteryState];
      if (power is! String ||
          ((power == 'charging' || power == 'full') != charging)) {
        return false;
      }
    }
    if (device != null) {
      final platform = context[ContextKeys.platform];
      final model =
          context[ContextKeys.deviceModel]?.toString().toLowerCase() ?? '';
      final matches = switch (device) {
        'laptop' ||
        'desktop' ||
        'computer' => const {'linux', 'macOS', 'windows'}.contains(platform),
        'phone' =>
          (platform == 'android' || platform == 'iOS') &&
              !model.contains('ipad'),
        'tablet' => model.contains('ipad') || model.contains('tablet'),
        'ipad' => model.contains('ipad'),
        'iphone' =>
          model.contains('iphone') || (platform == 'iOS' && model.isEmpty),
        'mac' || 'macbook' || 'macos' => platform == 'macOS',
        'ios' => platform == 'iOS',
        _ => platform == device || model.contains(device!),
      };
      if (!matches) return false;
    }
    if (nearPlaces.isNotEmpty) {
      final place = context[ContextKeys.place];
      if (place is! String ||
          !CoarsePlace.isValid(place) ||
          !nearPlaces.any(
            (hash) => CoarsePlace.distanceKm(hash, place) <= 1.5,
          )) {
        return false;
      }
    }
    return true;
  }
}

abstract final class ContextSearch {
  static const _days = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  static ContextQuery parse(
    String input, {
    required DateTime now,
    Map<String, String> places = const {},
  }) {
    var text = input.trim().toLowerCase();
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(int offset, [int hour = 0]) =>
        DateTime(now.year, now.month, now.day + offset, hour);
    final monday = 1 - now.weekday;
    final phrases = <String, TimeRange>{
      'yesterday morning': TimeRange(day(-1), day(-1, 12)),
      'yesterday afternoon': TimeRange(day(-1, 12), day(-1, 18)),
      'yesterday evening': TimeRange(day(-1, 18), today),
      'this morning': TimeRange(today, day(0, 12)),
      'this afternoon': TimeRange(day(0, 12), day(0, 18)),
      'this evening': TimeRange(day(0, 18), day(1)),
      'last night': TimeRange(day(-1, 18), day(0, 6)),
      'last week': TimeRange(day(monday - 7), day(monday)),
      'this week': TimeRange(day(monday), day(monday + 7)),
      'past week': TimeRange(day(-6), day(1)),
      'last month': TimeRange(
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
      ),
      'this month': TimeRange(
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1),
      ),
      'yesterday': TimeRange(day(-1), today),
      'today': TimeRange(today, day(1)),
    };
    TimeRange? range;
    for (final entry in phrases.entries) {
      final pattern = RegExp('\\b${entry.key}\\b');
      if (!pattern.hasMatch(text)) continue;
      range = entry.value;
      text = text.replaceFirst(pattern, ' ');
      break;
    }
    if (range == null) {
      final rolling = RegExp(r'\b(?:past|last) ([1-9][0-9]?) days?\b')
          .firstMatch(text);
      if (rolling != null) {
        range = TimeRange(day(1 - int.parse(rolling[1]!)), day(1));
        text = text.replaceRange(rolling.start, rolling.end, ' ');
      }
    }
    if (range == null) {
      final weekday = RegExp('\\b(on|last) (${_days.join('|')})\\b')
          .firstMatch(text);
      if (weekday != null) {
        var daysAgo = (now.weekday - (_days.indexOf(weekday[2]!) + 1)) % 7;
        if (daysAgo == 0 && weekday[1] == 'last') daysAgo = 7;
        range = TimeRange(day(-daysAgo), day(1 - daysAgo));
        text = text.replaceRange(weekday.start, weekday.end, ' ');
      }
    }

    final power = RegExp(
      r'\b(?:(?:when|while) (not )?charging|on (battery|power))\b',
    ).firstMatch(text);
    final charging = power == null
        ? null
        : power[1] == null && power[2] != 'battery';
    if (power != null) text = text.replaceRange(power.start, power.end, ' ');

    final deviceMatch = RegExp(
      r'\bon (?:my |the )?(laptop|computer|desktop|phone|tablet|android|ios|iphone|ipad|macbook|macos|mac|windows|linux|web|pixel)\b',
    ).firstMatch(text);
    if (deviceMatch != null) {
      text = text.replaceRange(deviceMatch.start, deviceMatch.end, ' ');
    }

    final named = places.values.toSet().toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    var nearPlaces = <String>[];
    for (final label in named) {
      final escaped = RegExp.escape(label.toLowerCase());
      final pattern = RegExp('\\bnear (?:the )?$escaped(?=\\W|\$)');
      if (!pattern.hasMatch(text)) continue;
      nearPlaces = places.entries
          .where(
            (entry) =>
                entry.value.toLowerCase() == label.toLowerCase() &&
                CoarsePlace.isValid(entry.key),
          )
          .map((entry) => entry.key)
          .toList();
      text = text.replaceFirst(pattern, ' ');
      break;
    }
    return ContextQuery(
      text: text.replaceAll(RegExp(r'\s+'), ' ').trim(),
      range: range,
      charging: charging,
      device: deviceMatch?[1],
      nearPlaces: nearPlaces,
    );
  }

  static List<GhostThread> rank(
    Iterable<GhostThread> threads,
    ContextQuery query,
    EmbeddingProvider embeddings,
  ) {
    final needle = query.text.toLowerCase();
    final encoded = needle.isEmpty
        ? const <double>[]
        : embeddings.embed(needle);
    final matches = <({GhostThread thread, double score})>[];
    for (final thread in threads) {
      if (!query.accepts(thread)) continue;
      final literal = thread.searchableText.toLowerCase().contains(needle);
      final stored = thread.embeddingVersion == embeddings.version
          ? thread.embedding
          : embeddings.embed(thread.searchableText);
      final similarity = literal
          ? 1.0
          : embeddings.cosineSimilarity(encoded, stored);
      if (literal || similarity >= 0.3) {
        matches.add((thread: thread, score: similarity));
      }
    }
    matches.sort((a, b) {
      if (a.thread.pinned != b.thread.pinned) return a.thread.pinned ? -1 : 1;
      final score = b.score.compareTo(a.score);
      return score == 0
          ? b.thread.createdAt.compareTo(a.thread.createdAt)
          : score;
    });
    return matches.map((match) => match.thread).toList();
  }
}
