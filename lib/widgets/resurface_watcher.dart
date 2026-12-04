import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../screens/thread_edit_screen.dart';
import '../services/automation_service.dart';
import '../services/background_runtime.dart';
import '../services/resurface_learning.dart';
import '../services/resurfacing_service.dart';

class ResurfaceWatcher extends ConsumerStatefulWidget {
  const ResurfaceWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ResurfaceWatcher> createState() => _ResurfaceWatcherState();
}

class _ResurfaceWatcherState extends ConsumerState<ResurfaceWatcher>
    with WidgetsBindingObserver {
  bool _isChecking = false;
  Timer? _foregroundHeartbeat;
  Timer? _desktopReminders;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (AutomationService.desktop) {
      _desktopReminders = Timer.periodic(BackgroundRuntime.interval, (_) async {
        if (WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed ||
            !ref.read(settingsProvider).backgroundResurfacing) {
          return;
        }
        try {
          await BackgroundRuntime.run(notificationsReady: true);
        } on Object {
          debugPrint('Desktop reminders could not finish.');
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _foreground();
    });
  }

  @override
  void dispose() {
    _foregroundHeartbeat?.cancel();
    _desktopReminders?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foregroundHeartbeat?.cancel();
      if (BackgroundRuntime.supported) unawaited(_setForeground(false));
    }
  }

  void _foreground() {
    if (BackgroundRuntime.supported) {
      unawaited(_setForeground(true));
      _foregroundHeartbeat?.cancel();
      _foregroundHeartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(_setForeground(true));
      });
    }
    ref.invalidate(activeThreadsProvider);
    unawaited(_check());
  }

  Future<void> _setForeground(bool active) async {
    try {
      await ref.read(resurfacingServiceProvider).setForeground(active);
    } on Object {
      debugPrint('Could not update the foreground signal.');
    }
  }

  bool _canDisplay() =>
      mounted &&
      ModalRoute.isCurrentOf(context) == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> _check() async {
    if (_isChecking || !mounted) return;
    _isChecking = true;
    final settings = ref.read(settingsProvider);
    final resurfacing = ref.read(resurfacingServiceProvider);
    final storage = ref.read(storageServiceProvider);
    final widgets = ref.read(homeWidgetServiceProvider);
    try {
      final killed = await resurfacing.autoKillStale(
        enabled: settings.autoKillAfter90Days,
      );
      if (killed > 0 && mounted) ref.invalidate(activeThreadsProvider);
      if (_canDisplay()) {
        final delivery = await resurfacing.checkAndResurface(
          settings: settings,
          canDisplay: _canDisplay,
        );
        if (delivery != null) {
          if (_canDisplay()) {
            ref.invalidate(activeThreadsProvider);
            await _showCard(delivery);
          } else {
            await resurfacing.cancelDelivery(delivery);
          }
        }
      }
      if (!mounted) return;
      await widgets.refresh(
        activeThreads: await storage.getActiveThreads(),
        hidePreview: ref.read(settingsProvider).hidePreviews,
        relevant: (await resurfacing.findRelevant(
          settings: settings,
          limit: 3,
        )).map((match) => match.thread).toList(),
      );
    } on Object {
      debugPrint('Resurfacing could not finish.');
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _showCard(SurfaceDelivery delivery) async {
    final match = delivery.match;
    final settings = ref.read(settingsProvider);
    final resurfacing = ref.read(resurfacingServiceProvider);
    final action =
        await showModalBottomSheet<
          ({SurfaceOutcome outcome, SnoozePeriod snooze})
        >(
          context: context,
          showDragHandle: true,
          builder: (context) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [
                Text(
                  'An unfinished thought',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  match.thread.content.trim().isEmpty
                      ? 'Voice or photo thought'
                      : match.thread.content,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
                if (match.reasons.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Why am I seeing this?'),
                    children: [
                      for (final reason in match.reasons)
                        ListTile(title: Text(reason), dense: true),
                    ],
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.pop(context, (
                        outcome: SurfaceOutcome.continued,
                        snooze: SnoozePeriod.hour,
                      )),
                      child: const Text('Continue'),
                    ),
                    PopupMenuButton<SnoozePeriod>(
                      onSelected: (period) => Navigator.pop(context, (
                        outcome: SurfaceOutcome.snoozed,
                        snooze: period,
                      )),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: SnoozePeriod.hour,
                          child: Text('1 hour'),
                        ),
                        PopupMenuItem(
                          value: SnoozePeriod.tonight,
                          child: Text('Tonight'),
                        ),
                        PopupMenuItem(
                          value: SnoozePeriod.tomorrow,
                          child: Text('Tomorrow'),
                        ),
                      ],
                      child: const Chip(label: Text('Snooze')),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, (
                        outcome: SurfaceOutcome.killed,
                        snooze: SnoozePeriod.hour,
                      )),
                      child: const Text('Kill'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
    final outcome = action?.outcome ?? SurfaceOutcome.dismissed;
    await resurfacing.recordOutcome(
      threadId: match.thread.id,
      eventId: delivery.event.id,
      outcome: outcome,
      settings: settings,
      snooze: action?.snooze ?? SnoozePeriod.hour,
    );
    if (!mounted) return;
    ref.invalidate(activeThreadsProvider);
    ref.invalidate(threadProvider(match.thread.id));
    if (outcome == SurfaceOutcome.continued) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ThreadEditScreen(threadId: match.thread.id),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
