import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/ghost_thread.dart';
import 'notification_service.dart';
import 'resurface_learning.dart';

/// Publishes only the fields needed by the home-screen widget.
class HomeWidgetService {
  const HomeWidgetService();

  static const appGroup = 'group.com.ghostthread.ghostThread';
  static const cardsKey = 'ghost_thread_cards';
  static const androidProvider =
      'com.ghostthread.ghost_thread.GhostThreadWidgetProvider';
  static const iosWidgetName = 'GhostThreadWidget';

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> refresh({
    required List<GhostThread> activeThreads,
    bool hidePreview = true,
    List<GhostThread> relevant = const [],
  }) async {
    if (!supported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(appGroup);
      }
      final active = {for (final thread in activeThreads) thread.id: thread};
      final ordered = {
        for (final thread in relevant)
          if (active.containsKey(thread.id)) thread.id: active[thread.id]!,
        ...active,
      };
      final cards = [
        for (final thread in ordered.values.take(3))
          {
            'id': thread.id,
            'text': hidePreview || thread.content.trim().isEmpty
                ? NotificationService.privatePreview
                : NotificationService.truncateSnippet(
                    thread.content,
                    limit: 140,
                  ),
          },
      ];
      await HomeWidget.saveWidgetData<String>(cardsKey, jsonEncode(cards));
      // Remove the plaintext key used by the v1 widget before refreshing it.
      await HomeWidget.saveWidgetData<String>('ghost_thread_snippet', null);
      await HomeWidget.saveWidgetData<String>('ghost_thread_id', null);
      await HomeWidget.updateWidget(
        androidName: androidProvider,
        iOSName: iosWidgetName,
      );
    } on Object {
      debugPrint('The home-screen widget could not be refreshed.');
    }
  }

  static String? threadIdFromUri(Uri? uri) {
    if (uri == null || uri.scheme != 'ghostthread' || uri.host != 'thread') {
      return null;
    }
    final segments = uri.pathSegments;
    return segments.length == 1 && SurfaceAction.validId(segments.single)
        ? segments.single
        : null;
  }

  static SurfaceAction? actionFromUri(Uri? uri) {
    if (uri == null || uri.scheme != 'ghostthread' || uri.host != 'action') {
      return null;
    }
    final parts = uri.pathSegments;
    if (parts.length != 2 || !SurfaceAction.validId(parts.last)) return null;
    final outcome = switch (parts.first) {
      'continue' => SurfaceOutcome.continued,
      'kill' => SurfaceOutcome.killed,
      _ => null,
    };
    return outcome == null ? null : SurfaceAction(parts.last, null, outcome);
  }
}
