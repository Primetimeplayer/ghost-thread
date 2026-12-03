import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ghost_thread.dart';
import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../screens/thread_edit_screen.dart';
import '../services/matching_service.dart';

class ResurfaceWatcher extends ConsumerStatefulWidget {
  const ResurfaceWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ResurfaceWatcher> createState() => _ResurfaceWatcherState();
}

class _ResurfaceWatcherState extends ConsumerState<ResurfaceWatcher>
    with WidgetsBindingObserver {
  bool _isChecking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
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
    try {
      final killed = await resurfacing.autoKillStale(
        enabled: settings.autoKillAfter90Days,
      );
      if (killed > 0 && mounted) ref.invalidate(activeThreadsProvider);
      if (!_canDisplay()) return;
      final match = await resurfacing.checkAndResurface(
        settings: settings,
        canDisplay: _canDisplay,
      );
      if (match != null && _canDisplay()) {
        ref.invalidate(activeThreadsProvider);
        await _showCard(match);
      }
      if (!mounted) return;
      await ref
          .read(homeWidgetServiceProvider)
          .refresh(
            activeThreads: await storage.getActiveThreads(),
            hidePreview: ref.read(settingsProvider).hidePreviews,
          );
    } on Object {
      debugPrint('The resurfacing check could not finish.');
    } finally {
      _isChecking = false;
    }
  }

  Future<void> _showCard(ThreadMatch match) async {
    final action = await showModalBottomSheet<String>(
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
              match.thread.content,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () => Navigator.pop(context, 'continue'),
                  child: const Text('Continue'),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, 'snooze'),
                  child: const Text('Snooze'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, 'kill'),
                  child: const Text('Kill'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    final storage = ref.read(storageServiceProvider);
    switch (action) {
      case 'continue':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ThreadEditScreen(threadId: match.thread.id),
          ),
        );
      case 'kill':
        await storage.softDeleteThread(match.thread.id);
      case 'snooze':
        await storage.mutateThread(
          match.thread.id,
          (GhostThread thread) => thread.copyWith(
            snoozedUntil: DateTime.now().add(const Duration(hours: 1)),
          ),
        );
    }
    if (mounted) ref.invalidate(activeThreadsProvider);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
