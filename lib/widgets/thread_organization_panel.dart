import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ghost_thread.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../screens/thread_detail_screen.dart';
import '../services/thread_organization.dart';
import 'text_entry_dialog.dart';

class ThreadOrganizationPanel extends ConsumerWidget {
  const ThreadOrganizationPanel({required this.thread, super.key});
  final GhostThread thread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final properties = ref.watch(settingsProvider);
    final library = ref.watch(libraryThreadsProvider).value ?? [];
    final storage = ref.read(storageServiceProvider);
    final links = library.where((item) => thread.linkedIds.contains(item.id));
    final candidates = library
        .where(
          (item) =>
              item.id != thread.id &&
              item.isActive &&
              !thread.linkedIds.contains(item.id),
        )
        .toList();
    final similar = properties.suggestLinks
        ? ThreadOrganization.suggestLinks(
            thread,
            candidates,
            ref.read(embeddingServiceProvider),
          )
        : const <GhostThread>[];
    final tags = properties.suggestTags
        ? ThreadOrganization.suggestTags(thread, library)
        : const <String>[];

    Future<void> setTags(String tag, {bool remove = false}) async {
      await storage.mutateThread(
        thread.id,
        (value) => value.copyWith(
          tags: remove
              ? value.tags.where((saved) => saved != tag).toList()
              : {...value.tags, tag}.take(20).toList(),
          updatedAt: DateTime.now(),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: Icon(
                thread.pinned ? Icons.push_pin : Icons.push_pin_outlined,
              ),
              label: Text(thread.pinned ? 'Unpin' : 'Pin'),
              onPressed: () => storage.mutateThread(
                thread.id,
                (value) => value.copyWith(
                  pinned: !value.pinned,
                  updatedAt: DateTime.now(),
                ),
              ),
            ),
            ActionChip(
              avatar: Icon(
                thread.archived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
              label: Text(thread.archived ? 'Unarchive' : 'Archive'),
              onPressed: () => storage.mutateThread(
                thread.id,
                (value) => value.copyWith(
                  archived: !value.archived,
                  updatedAt: DateTime.now(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Tags', style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final tag in thread.tags)
              InputChip(
                label: Text(tag),
                onDeleted: () => setTags(tag, remove: true),
              ),
            ActionChip(
              label: const Text('Add tag'),
              avatar: const Icon(Icons.add),
              onPressed: () async {
                final proposed = await askForText(
                  context,
                  title: 'Add tag',
                  label: 'Tag',
                  limit: 32,
                );
                if (proposed == null) return;
                final tag = ThreadOrganization.normalizeTag(proposed);
                if (tag != null) {
                  await setTags(tag);
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Use letters, numbers, spaces or hyphens.'),
                    ),
                  );
                }
              },
            ),
            for (final tag in tags)
              ActionChip(
                avatar: const Icon(Icons.add),
                label: Text(tag),
                onPressed: () => setTags(tag),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Linked threads', style: Theme.of(context).textTheme.titleMedium),
        for (final item in links)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ThreadDetailScreen(threadId: item.id),
              ),
            ),
            trailing: IconButton(
              tooltip: 'Unlink',
              icon: const Icon(Icons.link_off),
              onPressed: () =>
                  storage.linkThreads(thread.id, item.id, linked: false),
            ),
          ),
        TextButton.icon(
          onPressed: candidates.isEmpty
              ? null
              : () async {
                  final link = await showModalBottomSheet<GhostThread>(
                    context: context,
                    showDragHandle: true,
                    builder: (context) => SafeArea(
                      child: ListView(
                        children: [
                          for (final item in candidates)
                            ListTile(
                              title: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, item),
                            ),
                        ],
                      ),
                    ),
                  );
                  if (link != null) {
                    await storage.linkThreads(thread.id, link.id, linked: true);
                  }
                },
          icon: const Icon(Icons.link),
          label: const Text('Link a thread'),
        ),
        if (similar.isNotEmpty) ...[
          Text(
            'Suggested links',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final item in similar)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Add suggested link',
                icon: const Icon(Icons.add_link),
                onPressed: () =>
                    storage.linkThreads(thread.id, item.id, linked: true),
              ),
            ),
        ],
      ],
    );
  }
}
