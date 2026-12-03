import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'resurface_learning.dart';

typedef NotificationHandler = void Function(NotificationResponse);

class SurfaceAction {
  const SurfaceAction(this.threadId, this.eventId, this.outcome);
  final String threadId;
  final String? eventId;
  final SurfaceOutcome outcome;

  static SurfaceAction? fromResponse(NotificationResponse response) {
    final parts = response.payload?.split('/') ?? [];
    if (parts.isEmpty ||
        parts.length > 2 ||
        parts.any((part) => !validId(part))) {
      return null;
    }
    final outcome = switch (response.actionId) {
      'kill' => SurfaceOutcome.killed,
      'snooze' => SurfaceOutcome.snoozed,
      'com.apple.UNNotificationDismissActionIdentifier' =>
        SurfaceOutcome.dismissed,
      _ => SurfaceOutcome.continued,
    };
    return SurfaceAction(
      parts.first,
      parts.length == 2 ? parts.last : null,
      outcome,
    );
  }

  static bool validId(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id);
}

/// Local notifications for background deliveries only.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const channelId = 'ghost_thread_resurface';
  static const category = 'ghost_thread_actions';
  static const privatePreview = 'You have an unfinished thought';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init({
    NotificationHandler? onAction,
    NotificationHandler? onBackgroundAction,
  }) async {
    if (kIsWeb || (_ready && onAction == null)) return;
    try {
      final apple = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
        notificationCategories: [
          DarwinNotificationCategory(
            category,
            actions: [
              DarwinNotificationAction.plain(
                'continue',
                'Continue',
                options: {DarwinNotificationActionOption.foreground},
              ),
              DarwinNotificationAction.plain('snooze', 'Snooze 1 h'),
              DarwinNotificationAction.plain(
                'kill',
                'Kill',
                options: {DarwinNotificationActionOption.destructive},
              ),
            ],
            options: const {
              DarwinNotificationCategoryOption.customDismissAction,
            },
          ),
        ],
      );
      _ready =
          await _plugin.initialize(
            settings: InitializationSettings(
              android: const AndroidInitializationSettings(
                '@mipmap/ic_launcher',
              ),
              iOS: apple,
              macOS: apple,
              linux: const LinuxInitializationSettings(
                defaultActionName: 'Open GhostThread',
              ),
              windows: const WindowsInitializationSettings(
                appName: 'GhostThread',
                appUserModelId: 'GhostThread.Local.GhostThread',
                guid: '9657b538-a126-4a2d-b017-73edc4fe3a1c',
              ),
            ),
            onDidReceiveNotificationResponse: onAction,
            onDidReceiveBackgroundNotificationResponse: onBackgroundAction,
          ) ??
          false;
    } on Object {
      _ready = false;
    }
  }

  Future<bool> requestPermission() async {
    if (!_ready) return false;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
    }
    final mac = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (mac != null) {
      return await mac.requestPermissions(
            alert: true,
            badge: false,
            sound: true,
          ) ??
          false;
    }
    return true;
  }

  Future<NotificationResponse?> launchResponse() async {
    if (!_ready) return null;
    try {
      final info = await _plugin.getNotificationAppLaunchDetails();
      return info?.didNotificationLaunchApp == true
          ? info!.notificationResponse
          : null;
    } on Object {
      return null;
    }
  }

  Future<void> clearPreviews() async {
    if (_ready) await _plugin.cancelAll();
  }

  Future<bool> showResurface({
    required SurfaceEvent event,
    required String snippet,
    required bool hidePreview,
  }) async {
    if (!_ready) return false;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null && await android.areNotificationsEnabled() == false) {
        return false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null && (await ios.checkPermissions())?.isEnabled == false) {
        return false;
      }
      await _plugin.show(
        id: event.id.hashCode & 0x7fffffff,
        title: 'GhostThread',
        body: hidePreview || snippet.trim().isEmpty
            ? privatePreview
            : truncateSnippet(snippet),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            'Thought resurfacing',
            channelDescription:
                'Unfinished thoughts resurfaced at the right moment.',
            importance: Importance.defaultImportance,
            actions: [
              AndroidNotificationAction(
                'continue',
                'Continue',
                showsUserInterface: true,
              ),
              AndroidNotificationAction('snooze', 'Snooze 1 h'),
              AndroidNotificationAction('kill', 'Kill'),
            ],
          ),
          iOS: DarwinNotificationDetails(
            categoryIdentifier: category,
            dismissIsolate: NotificationDismissedIsolate.background,
          ),
          macOS: DarwinNotificationDetails(categoryIdentifier: category),
        ),
        payload: '${event.threadId}/${event.id}',
      );
      return true;
    } on Object {
      return false;
    }
  }

  static String truncateSnippet(String text, {int limit = 80}) {
    final chars = text.replaceAll(RegExp(r'\s+'), ' ').trim().runes.toList();
    if (chars.length <= limit) return String.fromCharCodes(chars);
    return '${String.fromCharCodes(chars.take(limit - 1))}…';
  }
}
