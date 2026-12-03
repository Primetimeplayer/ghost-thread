import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quick_actions/quick_actions.dart';

import 'models/app_settings.dart';
import 'providers/settings_provider.dart';
import 'providers/thread_providers.dart';
import 'screens/capture_screen.dart';
import 'screens/home_screen.dart';
import 'screens/thread_detail_screen.dart';
import 'screens/thread_edit_screen.dart';
import 'services/background_runtime.dart';
import 'services/embedding_service.dart';
import 'services/home_widget_service.dart';
import 'services/notification_service.dart';
import 'services/private_store.dart';
import 'services/resurface_learning.dart';
import 'services/settings_service.dart';
import 'services/storage_service.dart';
import 'widgets/resurface_watcher.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await PrivateStore.open();
  final storage = StorageService(store);
  final settings = await SettingsService.init(store);

  try {
    await storage.backfillEmbeddings(const EmbeddingService());
  } on Object {
    debugPrint('Embedding backfill could not finish.');
  }

  final notifications = NotificationService.instance;
  await notifications.init(
    onAction: (response) {
      final action = SurfaceAction.fromResponse(response);
      if (action != null) unawaited(_handleAction(action));
    },
    onBackgroundAction: notificationBackgroundAction,
  );
  runApp(
    ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        settingsServiceProvider.overrideWithValue(settings),
      ],
      child: const GhostThreadApp(),
    ),
  );

  final launch = await notifications.launchResponse();
  final action = launch == null ? null : SurfaceAction.fromResponse(launch);
  if (action != null) unawaited(_handleAction(action));
  unawaited(_startPlatformFeatures(settings.load()));
}

Future<void> _startPlatformFeatures(AppSettings settings) async {
  try {
    if (HomeWidgetService.supported) {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(HomeWidgetService.appGroup);
      }
      await HomeWidget.registerInteractivityCallback(widgetBackgroundAction);
      _handleWidgetUri(await HomeWidget.initiallyLaunchedFromHomeWidget());
      HomeWidget.widgetClicked.listen(_handleWidgetUri);
    }
    if (BackgroundRuntime.supported) {
      const shortcuts = QuickActions();
      await shortcuts.initialize((type) {
        if (type == 'voice') _navigate(const CaptureScreen(startVoice: true));
        if (type == 'capture') _navigate(const CaptureScreen());
      });
      await shortcuts.setShortcutItems([
        const ShortcutItem(type: 'capture', localizedTitle: 'Capture thought'),
        if (settings.voiceCapture)
          const ShortcutItem(type: 'voice', localizedTitle: 'Record thought'),
      ]);
      await BackgroundRuntime.start(
        settings.backgroundResurfacing && settings.resurface,
      );
    }
  } on Object {
    debugPrint('Some platform integrations could not start.');
  }
}

void _handleWidgetUri(Uri? uri) {
  final action = HomeWidgetService.actionFromUri(uri);
  if (action?.outcome == SurfaceOutcome.continued) {
    unawaited(_handleAction(action!));
  } else if (HomeWidgetService.threadIdFromUri(uri) case final id?) {
    _navigate(ThreadDetailScreen(threadId: id));
  } else if (uri?.scheme == 'ghostthread' && uri?.host == 'capture') {
    _navigate(CaptureScreen(startVoice: uri?.path == '/voice'));
  }
}

Future<void> _handleAction(SurfaceAction action) async {
  try {
    await applyBackgroundAction(action);
  } on Object {
    debugPrint('Could not save the resurfacing response.');
  }
  if (action.outcome == SurfaceOutcome.continued) {
    _navigate(ThreadEditScreen(threadId: action.threadId));
  }
}

void _navigate(Widget screen) {
  void open() => appNavigatorKey.currentState?.push(
    MaterialPageRoute<void>(builder: (_) => screen),
  );
  if (appNavigatorKey.currentState != null) {
    open();
  } else {
    WidgetsBinding.instance.addPostFrameCallback((_) => open());
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}

/// Root widget for GhostThread.
class GhostThreadApp extends ConsumerWidget {
  const GhostThreadApp({super.key});

  static const Color _seedColor = Color(0xFF6750A4);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      settingsProvider.select((settings) => settings.themeMode),
    );

    return MaterialApp(
      title: 'GhostThread',
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _seedColor),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: switch (themeMode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      home: const ResurfaceWatcher(child: HomeScreen()),
    );
  }
}
