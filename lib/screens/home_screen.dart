import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/context_template.dart';
import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import '../widgets/thread_media.dart';
import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/context_search.dart';
import '../services/matching_service.dart';
import '../widgets/install_banner.dart';
import '../widgets/press_scale.dart';
import 'capture_screen.dart';
import 'settings_screen.dart';
import 'thread_detail_screen.dart';

/// Lists every active ghost thread, newest first, with search.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.showRelevantOnOpen = false});

  final bool showRelevantOnOpen;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static final DateFormat _dateFormat = DateFormat.yMMMd().add_jm();
  static final DateFormat _shortDate = DateFormat.MMMd().add_jm();

  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _tag;
  bool _archived = false;
  bool _isMatching = false;

  @override
  void initState() {
    super.initState();
    if (widget.showRelevantOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _findRelevantThreads();
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openCapture() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CaptureScreen()));
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Future<void> _findRelevantThreads([ContextTemplate? template]) async {
    if (_isMatching) {
      return;
    }
    setState(() => _isMatching = true);

    List<ThreadMatch>? matches;
    try {
      matches = await ref
          .read(resurfacingServiceProvider)
          .findRelevant(
            settings: ref.read(settingsProvider),
            template: template?.signals,
          );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not find relevant threads.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isMatching = false);
      }
    }

    if (!mounted || matches == null) {
      return;
    }
    await _showMatches(matches, template?.name);
  }

  Future<void> _showMatches(List<ThreadMatch> matches, String? templateName) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  templateName == null
                      ? 'Relevant right now'
                      : '$templateName mode',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                if (matches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Nothing matched the current context. '
                      'Capture a few more thoughts first.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                else
                  for (final match in matches)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ThreadDetailScreen(threadId: match.thread.id),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      match.thread.title,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${(match.score * 100).round()}%',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: theme.colorScheme.primary,
                                        ),
                                  ),
                                ],
                              ),
                              if (match.reasons.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  match.reasons.join(' · '),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<bool> _archive(GhostThread thread) async {
    final messenger = ScaffoldMessenger.of(context);
    final storage = ref.read(storageServiceProvider);
    try {
      await storage.mutateThread(
        thread.id,
        (current) =>
            current.copyWith(archived: true, updatedAt: DateTime.now()),
      );
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not archive this thought.')),
      );
      return false;
    }
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Thought archived'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await storage.mutateThread(
              thread.id,
              (current) =>
                  current.copyWith(archived: false, updatedAt: DateTime.now()),
            );
          },
        ),
      ),
    );
    return true;
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search thoughts',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear search',
                onPressed: _clearSearch,
              ),
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final threads = ref.watch(
      _archived ? archivedThreadsProvider : activeThreadsProvider,
    );
    final embeddings = ref.watch(embeddingServiceProvider);
    final settings = ref.watch(settingsProvider);
    final query = settings.contextSearch
        ? ContextSearch.parse(
            _query,
            now: DateTime.now(),
            places: settings.savedPlaces,
          )
        : ContextQuery(text: _query.trim());

    return Scaffold(
      appBar: AppBar(
        title: const Text('GhostThread'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const InstallBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _buildSearchField(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: const Text('Archived'),
                  selected: _archived,
                  onSelected: (value) => setState(() {
                    _archived = value;
                    _tag = null;
                  }),
                ),
                TextButton.icon(
                  onPressed: _isMatching ? null : () => _findRelevantThreads(),
                  icon: const Icon(Icons.travel_explore),
                  label: const Text('Find relevant thoughts'),
                ),
                if (settings.templates.isNotEmpty)
                  PopupMenuButton<ContextTemplate>(
                    tooltip: 'Choose context',
                    onSelected: _findRelevantThreads,
                    itemBuilder: (_) => [
                      for (final template in settings.templates)
                        PopupMenuItem(
                          value: template,
                          child: Text('${template.name} mode'),
                        ),
                    ],
                    child: const Chip(label: Text('Context modes')),
                  ),
              ],
            ),
          ),
          Expanded(
            child: threads.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _ErrorState(message: error.toString()),
              data: (items) {
                if (items.isEmpty && !_archived && _query.isEmpty) {
                  return _EmptyState(onCapture: _openCapture);
                }
                final tags =
                    items.expand((thread) => thread.tags).toSet().toList()
                      ..sort();
                final visible = ContextSearch.rank(
                  items.where(
                    (thread) => _tag == null || thread.tags.contains(_tag),
                  ),
                  query,
                  embeddings,
                );
                return Column(
                  children: [
                    if (tags.isNotEmpty)
                      SizedBox(
                        height: 48,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            for (final tag in tags)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: FilterChip(
                                  label: Text(tag),
                                  selected: tag == _tag,
                                  onSelected: (value) =>
                                      setState(() => _tag = value ? tag : null),
                                ),
                              ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: visible.isEmpty
                          ? _NoMatches(
                              query: _query.trim(),
                              onClear: () {
                                _clearSearch();
                                setState(() => _tag = null);
                              },
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                96,
                              ),
                              itemCount: visible.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final thread = visible[index];
                                final card = _ThreadCard(
                                  thread: thread,
                                  subtitle: _dateFormat.format(
                                    thread.createdAt,
                                  ),
                                  surfaceLabel: _surfaceLabel(thread),
                                );
                                return _archived
                                    ? card
                                    : Dismissible(
                                        key: ValueKey(thread.id),
                                        direction: DismissDirection.endToStart,
                                        background: _SwipeBackground(),
                                        confirmDismiss: (_) async {
                                          await _archive(thread);
                                          return false;
                                        },
                                        child: card,
                                      );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: PressScale(
        child: FloatingActionButton.large(
          onPressed: _openCapture,
          tooltip: 'Capture a thought',
          child: const Icon(Icons.add),
        ),
      ),
    );
  }

  static String _surfaceLabel(GhostThread thread) {
    final lastSurfaced = thread.lastSurfaced;
    if (lastSurfaced == null) {
      return 'Resurfaced ${thread.surfaceCount}×';
    }
    return 'Last surfaced ${_shortDate.format(lastSurfaced)}';
  }
}

class _SwipeBackground extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.archive_outlined,
        color: theme.colorScheme.onErrorContainer,
      ),
    );
  }
}

class _ThreadCard extends StatelessWidget {
  const _ThreadCard({
    required this.thread,
    required this.subtitle,
    required this.surfaceLabel,
  });

  final GhostThread thread;
  final String subtitle;
  final String surfaceLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Text(
          thread.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(subtitle, style: theme.textTheme.bodySmall),
              if (thread.tags.isNotEmpty)
                Text(
                  thread.tags.map((tag) => '#$tag').join(' '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              if (thread.pinned) const Icon(Icons.push_pin, size: 15),
              if (thread.surfaceCount > 0) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.history,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        surfaceLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        leading: switch (thread.attachments
            .where((item) => item.kind == AttachmentKind.photo)
            .firstOrNull) {
          final photo? => ThoughtPhoto(attachment: photo, thumbnail: true),
          _ when thread.attachments.isNotEmpty => const Icon(Icons.mic_none),
          _ => null,
        },
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ThreadDetailScreen(threadId: thread.id),
            ),
          );
        },
      ),
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              query.isEmpty
                  ? 'No thoughts to show.'
                  : 'No thoughts match "$query".',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: onClear,
              icon: const Icon(Icons.clear),
              label: const Text('Clear search'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCapture});

  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Nothing haunting you yet',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Capture the thought you keep putting off. GhostThread will '
              'bring it back when the moment fits.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onCapture,
              icon: const Icon(Icons.add),
              label: const Text('Capture a thought'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Could not load your threads.\n$message',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
