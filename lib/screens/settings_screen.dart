import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/automation_service.dart';
import '../services/background_runtime.dart';
import '../services/context_service.dart';
import '../services/crypto_service.dart';
import '../services/local_files.dart';
import '../widgets/secure_dialogs.dart';
import '../widgets/markdown_export_actions.dart';
import '../widgets/private_share_actions.dart';
import 'context_settings_screen.dart';
import 'sync_screen.dart';

/// Appearance, resurfacing, context signals and data export.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _SectionHeader(title: 'Appearance'),
          ListTile(
            title: const Text('Theme'),
            subtitle: Text(_themeLabel(settings.themeMode)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<AppThemeMode>(
              segments: const [
                ButtonSegment(
                  value: AppThemeMode.system,
                  label: Text('System'),
                ),
                ButtonSegment(value: AppThemeMode.light, label: Text('Light')),
                ButtonSegment(value: AppThemeMode.dark, label: Text('Dark')),
              ],
              selected: {settings.themeMode},
              showSelectedIcon: false,
              onSelectionChanged: (selection) {
                notifier.setThemeMode(selection.first);
              },
            ),
          ),
          const Divider(),
          const _SectionHeader(title: 'Resurfacing'),
          SwitchListTile(
            title: const Text('Resurface unfinished thoughts'),
            value: settings.resurface,
            onChanged: (value) async {
              await notifier.replace(settings.copyWith(resurface: value));
              await BackgroundRuntime.start(
                value && settings.backgroundResurfacing,
              );
            },
          ),
          SwitchListTile(
            title: const Text('Learn from my responses'),
            value: settings.learnResurfacing,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(learnResurfacing: value)),
          ),
          ListTile(
            title: const Text('Reset learning'),
            subtitle: const Text('Clear the learned weights'),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              await ref.read(resurfacingServiceProvider).resetLearning();
              if (messenger.mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Learning reset')),
                );
              }
            },
          ),
          if (BackgroundRuntime.supported || AutomationService.desktop) ...[
            SwitchListTile(
              title: const Text('Background notifications'),
              value: settings.backgroundResurfacing,
              onChanged: (value) async {
                final messenger = ScaffoldMessenger.of(context);
                if (value &&
                    !await ref
                        .read(notificationServiceProvider)
                        .requestPermission()) {
                  if (messenger.mounted) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Allow GhostThread notifications in device settings.',
                        ),
                      ),
                    );
                  }
                  return;
                }
                await notifier.replace(
                  settings.copyWith(backgroundResurfacing: value),
                );
                await BackgroundRuntime.start(value && settings.resurface);
              },
            ),
            ListTile(
              title: const Text('Daily notification limit'),
              trailing: DropdownButton<int>(
                value: settings.dailyNotificationLimit,
                onChanged: (value) {
                  if (value != null) {
                    notifier.replace(
                      settings.copyWith(dailyNotificationLimit: value),
                    );
                  }
                },
                items: [
                  for (var limit = 1; limit <= 12; limit++)
                    DropdownMenuItem(value: limit, child: Text('$limit')),
                ],
              ),
            ),
          ],
          SwitchListTile(
            title: const Text('Hide thought text in notifications and widgets'),
            value: settings.hidePreviews,
            onChanged: (value) async {
              final widgets = ref.read(homeWidgetServiceProvider);
              final notifications = ref.read(notificationServiceProvider);
              final storage = ref.read(storageServiceProvider);
              await notifier.setHidePreviews(value);
              if (value) await notifications.clearPreviews();
              await widgets.refresh(
                activeThreads: await storage.getActiveThreads(),
                hidePreview: value,
              );
            },
          ),
          ListTile(
            title: const Text('Focus text'),
            subtitle: Text(
              settings.focusText.isEmpty
                  ? 'Use recent thoughts'
                  : settings.focusText,
            ),
            onTap: () => _editFocus(context, notifier, settings.focusText),
          ),
          ListTile(
            title: const Text('Matching sensitivity'),
            subtitle: Text(
              'Only resurface threads scoring '
              '${(settings.matchSensitivity * 100).round()}% or higher.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Slider(
              value: settings.matchSensitivity,
              min: AppSettings.minSensitivity,
              max: AppSettings.maxSensitivity,
              divisions: 12,
              label: '${(settings.matchSensitivity * 100).round()}%',
              onChanged: notifier.setSensitivity,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bedtime_outlined),
            title: const Text('Quiet hours'),
            subtitle: Text(
              '${_formatMinutes(context, settings.quietStartMinutes)} – '
              '${_formatMinutes(context, settings.quietEndMinutes)}',
            ),
          ),
          ListTile(
            title: const Text('Quiet hours start'),
            trailing: Text(_formatMinutes(context, settings.quietStartMinutes)),
            onTap: () => _pickQuietHour(context, ref, isStart: true),
          ),
          ListTile(
            title: const Text('Quiet hours end'),
            trailing: Text(_formatMinutes(context, settings.quietEndMinutes)),
            onTap: () => _pickQuietHour(context, ref, isStart: false),
          ),
          const Divider(),
          const _SectionHeader(title: 'Context signals'),
          SwitchListTile(
            title: const Text('Time of day'),
            subtitle: const Text('Hour and weekday of capture'),
            value: settings.useTime,
            onChanged: notifier.setUseTime,
          ),
          SwitchListTile(
            title: const Text('Battery'),
            subtitle: const Text('Battery level of capture'),
            value: settings.useBattery,
            onChanged: notifier.setUseBattery,
          ),
          if (ContextService.supportsLocation) ...[
            SwitchListTile(
              title: const Text('Approximate location'),
              subtitle: const Text(
                'Saved as an area about one kilometre across',
              ),
              value: settings.useLocation,
              onChanged: (value) async {
                final signals = ref.read(contextServiceProvider);
                if (value) {
                  await _enableLocation(context, signals, notifier);
                } else {
                  await notifier.setUseLocation(false);
                  await signals.clearLocation();
                }
              },
            ),
            if (settings.useLocation)
              ListTile(
                title: const Text('Check location access'),
                onTap: () => _enableLocation(
                  context,
                  ref.read(contextServiceProvider),
                  notifier,
                ),
              ),
          ],
          SwitchListTile(
            title: const Text('Device'),
            subtitle: const Text('Platform and device model'),
            value: settings.useDevice,
            onChanged: notifier.setUseDevice,
          ),
          const Divider(),
          const _SectionHeader(title: 'Capture'),
          if (AutomationService.desktop)
            SwitchListTile(
              title: const Text('Global quick capture shortcut'),
              subtitle: Text(
                defaultTargetPlatform == TargetPlatform.macOS
                    ? '⌘⇧G'
                    : 'Ctrl+Shift+G',
              ),
              value: settings.desktopHotkey,
              onChanged: (value) async {
                await AutomationService.setHotkey(value);
                await notifier.replace(settings.copyWith(desktopHotkey: value));
              },
            ),
          if (BackgroundRuntime.supported)
            SwitchListTile(
              title: const Text('Accept captures from a paired watch'),
              value: settings.watchCapture,
              onChanged: (value) =>
                  notifier.replace(settings.copyWith(watchCapture: value)),
            ),
          SwitchListTile(
            title: const Text('Voice capture'),
            value: settings.voiceCapture,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(voiceCapture: value)),
          ),
          SwitchListTile(
            title: const Text('Offline transcripts'),
            value: settings.offlineTranscript,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(offlineTranscript: value)),
          ),
          SwitchListTile(
            title: const Text('Photo capture'),
            value: settings.photoCapture,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(photoCapture: value)),
          ),
          const Divider(),
          const _SectionHeader(title: 'Organization'),
          SwitchListTile(
            title: const Text('Natural-language search filters'),
            value: settings.contextSearch,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(contextSearch: value)),
          ),
          SwitchListTile(
            title: const Text('Suggest similar threads'),
            value: settings.suggestLinks,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(suggestLinks: value)),
          ),
          SwitchListTile(
            title: const Text('Suggest tags'),
            value: settings.suggestTags,
            onChanged: (value) =>
                notifier.replace(settings.copyWith(suggestTags: value)),
          ),
          ListTile(
            title: const Text('Places and context modes'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ContextSettingsScreen(),
              ),
            ),
          ),
          if (ref.watch(reembeddingProgressProvider).value case final progress?
              when progress.done < progress.total)
            ListTile(
              title: const Text('Updating the local search index'),
              subtitle: LinearProgressIndicator(
                value: progress.done / progress.total,
              ),
            ),
          const Divider(),
          const _SectionHeader(title: 'Housekeeping'),
          SwitchListTile(
            title: const Text('Auto-kill after 90 days'),
            subtitle: const Text(
              'Threads with no interaction for 90 days are put to rest. '
              'Nothing is deleted and exports still include them.',
            ),
            value: settings.autoKillAfter90Days,
            onChanged: notifier.setAutoKill,
          ),
          const Divider(),
          const _SectionHeader(title: 'Data'),
          ListTile(
            leading: const Icon(Icons.sync_outlined),
            title: const Text('Sync'),
            subtitle: Text(
              settings.syncEnabled ? 'Encrypted device sync' : 'Off',
            ),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const SyncScreen())),
          ),
          SwitchListTile(
            title: const Text('Private share files and QR codes'),
            value: settings.sharedThreadsEnabled,
            onChanged: (value) => notifier.replace(
              ref.read(settingsProvider).copyWith(sharedThreadsEnabled: value),
            ),
          ),
          const MarkdownExportActions(),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Export threads as JSON'),
            subtitle: const Text(
              'Active and finished threads, saved on this device',
            ),
            onTap: () => _export(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.lock_open),
            title: const Text('Import private thread'),
            subtitle: const Text('Decrypt a payload someone shared with you'),
            onTap: () => settings.sharedThreadsEnabled
                ? importPrivateShare(context, ref)
                : showImportThreadDialog(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.enhanced_encryption_outlined),
            title: const Text('Encrypted backup to device'),
            subtitle: const Text(
              'All threads and settings in one encrypted file',
            ),
            onTap: () => _createBackup(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore from backup'),
            subtitle: const Text('Merge into or replace local data'),
            onTap: () => _restoreBackup(context, ref),
          ),
        ],
      ),
    );
  }
}

Future<void> _enableLocation(
  BuildContext context,
  ContextService signals,
  SettingsNotifier notifier,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await signals.requestLocationAccess()) {
    await notifier.setUseLocation(true);
  } else if (messenger.mounted) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Approximate location is unavailable. Check your device settings.',
        ),
      ),
    );
  }
}

Future<void> _editFocus(
  BuildContext context,
  SettingsNotifier notifier,
  String current,
) async {
  final controller = TextEditingController(text: current);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Focus text'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 300,
        decoration: const InputDecoration(hintText: 'What are you working on?'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Clear'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result != null) await notifier.setFocusText(result);
}

String _themeLabel(AppThemeMode mode) {
  return switch (mode) {
    AppThemeMode.system => 'Follows your device setting',
    AppThemeMode.light => 'Always light',
    AppThemeMode.dark => 'Always dark',
  };
}

String _formatMinutes(BuildContext context, int minutes) {
  final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
  return MaterialLocalizations.of(context).formatTimeOfDay(
    time,
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

Future<void> _pickQuietHour(
  BuildContext context,
  WidgetRef ref, {
  required bool isStart,
}) async {
  final settings = ref.read(settingsProvider);
  final minutes = isStart
      ? settings.quietStartMinutes
      : settings.quietEndMinutes;

  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
  );
  if (picked == null) {
    return;
  }

  final value = picked.hour * 60 + picked.minute;
  final notifier = ref.read(settingsProvider.notifier);
  await (isStart ? notifier.setQuietStart(value) : notifier.setQuietEnd(value));
}

Future<void> _export(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);

  try {
    final path = await ref.read(exportServiceProvider).exportThreads();
    messenger.showSnackBar(SnackBar(content: Text('Exported to $path')));
  } on UnsupportedError {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('JSON export is not available in the browser yet.'),
      ),
    );
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Export failed. Please try again.')),
    );
  }
}

Future<void> _createBackup(BuildContext context, WidgetRef ref) async {
  final passphrase = await askPassphraseDialog(
    context,
    title: 'Encrypted backup',
    message:
        'The backup is encrypted with this passphrase. Keep it safe — it '
        'cannot be recovered, and neither can the backup without it.',
    actionLabel: 'Create backup',
    confirm: true,
  );
  if (passphrase == null || !context.mounted) {
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  try {
    final backup = ref.read(backupServiceProvider);
    final settings = ref.read(settingsProvider);
    if (kIsWeb) {
      final origin = context.findRenderObject();
      final rect = origin is RenderBox
          ? origin.localToGlobal(Offset.zero) & origin.size
          : null;
      final data = await backup.createEnvelope(
        settings: settings,
        passphrase: passphrase,
      );
      await LocalFiles.share(
        'ghostthread.ghostthread',
        'application/octet-stream',
        Uint8List.fromList(utf8.encode(data)),
        origin: rect,
      );
    } else {
      final path = await backup.createBackup(
        settings: settings,
        passphrase: passphrase,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('Encrypted backup saved to $path'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  } on CryptoException catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(error.message)));
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not create the backup.')),
    );
  }
}

Future<void> _restoreBackup(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final backupService = ref.read(backupServiceProvider);

  String? path;
  String? envelope;
  try {
    if (!kIsWeb) {
      final files = await backupService.listBackups();
      if (!context.mounted) return;
      if (files.isNotEmpty) {
        final selection = await _pickBackupFile(context, files);
        if (selection == null) return;
        path = selection.isEmpty ? null : selection;
      }
    }
    if (path == null) {
      final bytes = await LocalFiles.pick(['ghostthread']);
      if (bytes == null) return;
      envelope = utf8.decode(bytes);
    }
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not read the backup file.')),
    );
    return;
  }
  if (!context.mounted) return;

  final passphrase = await askPassphraseDialog(
    context,
    title: 'Restore backup',
    message: 'Enter the passphrase used for this backup file.',
    actionLabel: 'Unlock',
  );
  if (passphrase == null || !context.mounted) {
    return;
  }

  final replace = await askRestoreModeDialog(context);
  if (replace == null || !context.mounted) {
    return;
  }

  try {
    final backup = envelope != null
        ? await backupService.readEnvelope(envelope, passphrase)
        : await backupService.readBackup(path: path!, passphrase: passphrase);
    final count = await backupService.restore(backup, replace: replace);

    final restoredSettings = backup.settings;
    if (restoredSettings != null) {
      await ref
          .read(settingsProvider.notifier)
          .replace(
            restoredSettings.copyWith(
              syncEnabled: ref.read(settingsProvider).syncEnabled,
              lanSyncEnabled: ref.read(settingsProvider).lanSyncEnabled,
              sharedThreadsEnabled: ref
                  .read(settingsProvider)
                  .sharedThreadsEnabled,
            ),
          );
    }
    ref.invalidate(activeThreadsProvider);
    ref.invalidate(threadProvider);

    messenger.showSnackBar(
      SnackBar(content: Text('Restored $count thread${count == 1 ? '' : 's'}')),
    );
  } on CryptoException catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(error.message)));
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not restore this backup.')),
    );
  }
}

Future<String?> _pickBackupFile(BuildContext context, List<String> paths) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('Choose a backup'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(dialogContext, ''),
          child: const Text('Open a backup file'),
        ),
        for (final path in paths)
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(path),
            child: Text(
              path.split('/').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.primary,
          letterSpacing: 1,
        ),
      ),
    );
  }
}
