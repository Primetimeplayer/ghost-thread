import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/local_files.dart';
import '../services/markdown_export.dart';
import 'secure_dialogs.dart';

class MarkdownExportActions extends ConsumerWidget {
  const MarkdownExportActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = MarkdownExport(ref.read(storageServiceProvider));
    final places = ref.watch(
      settingsProvider.select((value) => value.savedPlaces),
    );
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.folder_zip_outlined),
          title: const Text('Export Markdown for Obsidian'),
          onTap: () async {
            final choice = await showDialog<bool>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Export Markdown'),
                children: [
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Share ZIP'),
                  ),
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Encrypt ZIP with passphrase'),
                  ),
                ],
              ),
            );
            if (!context.mounted || choice == null) return;
            final passphrase = choice
                ? await askPassphraseDialog(
                    context,
                    title: 'Protect the Markdown export',
                    message: 'Keep this passphrase to open the ZIP later.',
                    actionLabel: 'Encrypt',
                    confirm: true,
                  )
                : null;
            if (!context.mounted || (choice && passphrase == null)) return;
            final origin = _origin(context);
            try {
              final zip = await service.create(places);
              final bytes = passphrase == null
                  ? zip
                  : await service.encrypt(zip, passphrase);
              await LocalFiles.share(
                choice ? 'ghostthread.ghostarchive' : 'ghostthread.zip',
                choice ? 'application/octet-stream' : 'application/zip',
                bytes,
                origin: origin,
              );
            } on Object {
              if (context.mounted) {
                _notice(context, 'Could not export Markdown.');
              }
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.lock_open_outlined),
          title: const Text('Unlock a Markdown export'),
          onTap: () async {
            try {
              final file = await LocalFiles.pick(['ghostarchive']);
              if (file == null || !context.mounted) return;
              final passphrase = await askPassphraseDialog(
                context,
                title: 'Unlock Markdown export',
                message: 'Enter the export passphrase.',
                actionLabel: 'Unlock',
              );
              if (passphrase == null || !context.mounted) return;
              final origin = _origin(context);
              final zip = await service.decrypt(file, passphrase);
              await LocalFiles.share(
                'ghostthread.zip',
                'application/zip',
                zip,
                origin: origin,
              );
            } on Object {
              if (context.mounted) {
                _notice(context, 'Could not unlock this Markdown export.');
              }
            }
          },
        ),
      ],
    );
  }

  static Rect? _origin(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  static void _notice(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
}
