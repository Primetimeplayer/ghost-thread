import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import 'context_service.dart';
import 'embedding_service.dart';
import 'home_widget_service.dart';
import 'matching_service.dart';
import 'notification_service.dart';
import 'private_store.dart';
import 'resurface_learning.dart';
import 'resurfacing_service.dart';
import 'settings_service.dart';
import 'storage_service.dart';

class BackgroundRuntime {
  static const taskName = 'com.ghostthread.resurface';
  static const interval = Duration(minutes: 30);

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> start(bool enabled) async {
    if (!supported) return;
    final manager = Workmanager();
    if (!enabled) {
      await manager.cancelByUniqueName(taskName);
      return;
    }
    await manager.initialize(resurfaceCallbackDispatcher);
    await manager.registerPeriodicTask(
      taskName,
      taskName,
      frequency: interval,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(
        networkType: NetworkType.notRequired,
        requiresBatteryNotLow: true,
      ),
    );
  }

  static Future<void> run({bool notificationsReady = false}) async {
    final runtime = await _open();
    final settings = runtime.settings.load();
    if (!settings.backgroundResurfacing || !settings.resurface) return;
    if (await runtime.resurfacing.hasForeground(DateTime.now())) return;
    final notifications = NotificationService.instance;
    if (!notificationsReady) {
      await notifications.init(
        onBackgroundAction: notificationBackgroundAction,
      );
    }
    final delivery = await runtime.resurfacing.checkAndResurface(
      settings: settings,
      channel: SurfaceChannel.notification,
    );
    if (delivery != null) {
      final posted =
          !await runtime.resurfacing.hasForeground(DateTime.now()) &&
          await notifications.showResurface(
            event: delivery.event,
            snippet: delivery.match.thread.content,
            hidePreview: (await SettingsService.init(runtime.storage.store))
                .load()
                .hidePreviews,
          );
      if (!posted) await runtime.resurfacing.cancelDelivery(delivery);
    }
    await runtime.refreshWidget();
  }

  static Future<_LocalRuntime> _open() async {
    final store = await PrivateStore.open(background: true);
    final storage = StorageService(store);
    final context = ContextService(storage: storage);
    return _LocalRuntime(
      storage,
      await SettingsService.init(store),
      ResurfacingService(
        storage: storage,
        context: context,
        matching: MatchingService(embeddings: const EmbeddingService()),
      ),
    );
  }
}

class _LocalRuntime {
  const _LocalRuntime(this.storage, this.settings, this.resurfacing);
  final StorageService storage;
  final SettingsService settings;
  final ResurfacingService resurfacing;

  Future<void> refreshWidget() async {
    final preferences = settings.load();
    await const HomeWidgetService().refresh(
      activeThreads: await storage.getActiveThreads(),
      hidePreview: preferences.hidePreviews,
      relevant: (await resurfacing.findRelevant(
        settings: preferences,
        limit: 3,
      )).map((match) => match.thread).toList(),
    );
  }
}

@pragma('vm:entry-point')
void resurfaceCallbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  Workmanager().executeTask((task, _) async {
    if (task != BackgroundRuntime.taskName &&
        task != Workmanager.iOSBackgroundTask) {
      return true;
    }
    try {
      await BackgroundRuntime.run();
      return true;
    } on Object {
      return false;
    }
  });
}

@pragma('vm:entry-point')
void notificationBackgroundAction(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final action = SurfaceAction.fromResponse(response);
  if (action == null || action.outcome == SurfaceOutcome.continued) return;
  await applyBackgroundAction(action);
}

Future<void> applyBackgroundAction(SurfaceAction action) async {
  final runtime = await BackgroundRuntime._open();
  await runtime.resurfacing.recordOutcome(
    threadId: action.threadId,
    eventId: action.eventId,
    outcome: action.outcome,
    settings: runtime.settings.load(),
  );
  await runtime.refreshWidget();
}

@pragma('vm:entry-point')
Future<void> widgetBackgroundAction(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final action = HomeWidgetService.actionFromUri(uri);
  if (action != null && action.outcome != SurfaceOutcome.continued) {
    await applyBackgroundAction(action);
  }
}
