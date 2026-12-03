import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import '../widgets/thread_media.dart';
import '../widgets/thread_organization_panel.dart';
import '../providers/thread_providers.dart';
import '../providers/settings_provider.dart';
import '../widgets/private_share_actions.dart';
import '../widgets/secure_dialogs.dart';
import 'thread_edit_screen.dart';

/// Single thread with Continue / Kill actions.
class ThreadDetailScreen extends ConsumerWidget {
  const ThreadDetailScreen({super.key, required this.threadId});

  final String threadId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thread = ref.watch(threadProvider(threadId));

    return Scaffold(
      appBar: AppBar(title: const Text('Thread')),
      body: thread.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Could not load this thread.\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (value) => value == null
            ? const Center(child: Text('This thread no longer exists.'))
            : _ThreadDetailBody(
                thread: value,
                onContinue: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ThreadEditScreen(threadId: value.id),
                  ),
                ),
                onKill: () => _kill(context, ref, value),
                onShare: () => ref.read(settingsProvider).sharedThreadsEnabled
                    ? showPrivateShareOptions(context, ref, value)
                    : showShareThreadDialog(context, ref, value),
                onDelete: () => _permanentlyDelete(context, ref, value),
              ),
      ),
    );
  }
}

Future<void> _kill(
  BuildContext context,
  WidgetRef ref,
  GhostThread thread,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);

  try {
    await ref.read(storageServiceProvider).softDeleteThread(thread.id);
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not update this thread.')),
    );
    return;
  }

  ref.invalidate(threadProvider(thread.id));
  ref.invalidate(activeThreadsProvider);
  navigator.pop();
  messenger.showSnackBar(
    const SnackBar(
      content: Row(
        children: [
          Icon(Icons.check_circle_outline, size: 20),
          SizedBox(width: 8),
          Text('Thread put to rest'),
        ],
      ),
    ),
  );
}

Future<void> _permanentlyDelete(
  BuildContext context,
  WidgetRef ref,
  GhostThread thread,
) async {
  final storage = ref.read(storageServiceProvider);
  final confirm = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete this thought?'),
      content: const Text(
        'The thought and its attachments will be removed. Deletion syncs to paired devices.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirm != true) return;
  await storage.permanentlyDelete(thread.id);
  if (context.mounted) Navigator.of(context).pop();
}

class _ThreadDetailBody extends StatelessWidget {
  const _ThreadDetailBody({
    required this.thread,
    required this.onContinue,
    required this.onKill,
    required this.onShare,
    required this.onDelete,
  });

  final GhostThread thread;
  final VoidCallback onContinue;
  final VoidCallback onKill;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final createdAt = DateFormat.yMMMd().add_jm().format(thread.createdAt);
    final lastSurfaced = thread.lastSurfaced;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(thread.title, style: theme.textTheme.headlineSmall),
        for (final item in thread.attachments)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: switch (item.kind) {
              AttachmentKind.photo => ThoughtPhoto(attachment: item),
              AttachmentKind.voice => ThoughtAudio(attachment: item),
            },
          ),
        if (thread.transcript.isNotEmpty && thread.content.isNotEmpty)
          SelectableText(thread.transcript),
        if (thread.transcriptState == TranscriptState.unavailable ||
            (thread.transcriptState == TranscriptState.pending &&
                DateTime.now().difference(thread.createdAt).inSeconds >= 25))
          const Text('Transcript unavailable offline'),
        if (thread.transcriptState == TranscriptState.pending &&
            DateTime.now().difference(thread.createdAt).inSeconds < 25)
          const Text('Creating an offline transcript…'),
        const SizedBox(height: 24),
        _MetaRow(icon: Icons.schedule, text: 'Captured $createdAt'),
        if (lastSurfaced != null) ...[
          const SizedBox(height: 8),
          _MetaRow(
            icon: Icons.notifications_none,
            text:
                'Last surfaced '
                '${DateFormat.yMMMd().add_jm().format(lastSurfaced)}',
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            Chip(
              label: Text(
                thread.archived
                    ? 'Archived'
                    : thread.isActive
                    ? 'Active'
                    : 'Put to rest',
              ),
              visualDensity: VisualDensity.compact,
            ),
            if (thread.surfaceCount > 0)
              Chip(
                label: Text('Resurfaced ${thread.surfaceCount}×'),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (thread.notes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('History', style: theme.textTheme.titleMedium),
          for (final note in thread.notes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(note.text),
              subtitle: Text(DateFormat.yMMMd().add_jm().format(note.at)),
            ),
        ],
        if (thread.isActive) ...[
          const SizedBox(height: 16),
          ThreadOrganizationPanel(thread: thread),
        ],
        const SizedBox(height: 32),
        if (thread.isActive) ...[
          FilledButton.icon(
            onPressed: onContinue,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Continue'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onKill,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Kill thread'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: theme.colorScheme.error,
            ),
          ),
        ] else
          Text(
            'This thought is at rest. It no longer appears on the home list.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: onShare,
          icon: const Icon(Icons.lock_outline),
          label: const Text('Share privately'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
        ),
        TextButton(
          onPressed: onDelete,
          child: const Text('Delete permanently'),
        ),
      ],
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
