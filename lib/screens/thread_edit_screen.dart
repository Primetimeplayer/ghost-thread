import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../models/ghost_thread.dart';
import '../providers/thread_providers.dart';

class ThreadEditScreen extends ConsumerStatefulWidget {
  const ThreadEditScreen({required this.threadId, super.key});

  final String threadId;

  @override
  ConsumerState<ThreadEditScreen> createState() => _ThreadEditScreenState();
}

class _ThreadEditScreenState extends ConsumerState<ThreadEditScreen> {
  final _content = TextEditingController();
  final _note = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _content.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(GhostThread original) async {
    final content = _content.text.trim();
    final append = _note.text.trim();
    if (content.isEmpty && append.isEmpty && original.attachments.isEmpty) {
      return;
    }
    setState(() => _saving = true);
    final at = DateTime.now();
    final embeddings = ref.read(embeddingServiceProvider);
    try {
      await ref.read(storageServiceProvider).mutateThread(widget.threadId, (
        current,
      ) {
        final changed = content != original.content;
        final nextContent = changed ? content : current.content;
        final notes = [
          ...current.notes,
          if (changed &&
              nextContent != current.content &&
              current.content.isNotEmpty)
            ThreadNote(id: const Uuid().v4(), text: current.content, at: at),
          if (append.isNotEmpty)
            ThreadNote(id: const Uuid().v4(), text: append, at: at),
        ];
        return current.copyWith(
          content: nextContent,
          editedAt: at,
          updatedAt: at,
          embeddingVersion: embeddings.version,
          notes: notes,
          embedding: embeddings.embed(
            [nextContent, if (append.isNotEmpty) append].join(' '),
          ),
        );
      });
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save your changes.')),
      );
      return;
    }
    if (!mounted) return;
    ref.invalidate(threadProvider(widget.threadId));
    ref.invalidate(activeThreadsProvider);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(threadProvider(widget.threadId));
    return Scaffold(
      appBar: AppBar(title: const Text('Continue thought')),
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const Center(child: Text('Could not load this thought.')),
        data: (thread) {
          if (thread == null || !thread.isActive) {
            return const Center(child: Text('This thought is unavailable.'));
          }
          if (!_loaded) {
            _content.text = thread.content;
            _loaded = true;
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextField(
                controller: _content,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Thought'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Append a note'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : () => _save(thread),
                child: const Text('Save changes'),
              ),
            ],
          );
        },
      ),
    );
  }
}
