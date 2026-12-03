import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ghost_thread.dart';
import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/local_files.dart';
import '../services/share_service.dart';
import '../services/sync/pairing.dart';
import '../services/sync/qr_code.dart';
import '../services/sync/sync_service.dart';
import 'local_qr.dart';
import 'secure_dialogs.dart';
import 'text_entry_dialog.dart';

Future<void> showPrivateShareOptions(
  BuildContext context,
  WidgetRef ref,
  GhostThread thread,
) async {
  final origin = _origin(context);
  final share = ref.read(shareServiceProvider);
  final sync = SyncService(ref.read(storageServiceProvider));
  try {
    final peers = ref.read(settingsProvider).syncEnabled
        ? await sync.peers()
        : const <SyncPeer>[];
    if (!context.mounted) return;
    final recipient = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Protect this share'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'passphrase'),
            child: const Text('Use a passphrase'),
          ),
          for (final peer in peers)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, peer),
              child: Text('Encrypt for ${peer.name}'),
            ),
        ],
      ),
    );
    if (!context.mounted || recipient == null) return;
    final String payload;
    if (recipient is SyncPeer) {
      payload = await share.createPairedPayload(thread, sync, recipient);
    } else {
      final passphrase = await askPassphraseDialog(
        context,
        title: 'Protect the thought',
        message: 'Tell the recipient the passphrase separately.',
        actionLabel: 'Encrypt',
        confirm: true,
      );
      if (passphrase == null) return;
      payload = await share.createPayload(thread, passphrase);
    }
    if (!context.mounted) return;
    final ascii = encodeKey(utf8.encode(payload));
    final qrAvailable = ascii.length <= ShareQrFrames.maxPayloadLength;
    final option = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Share encrypted thought'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'file'),
            child: const Text('Share encrypted file'),
          ),
          if (qrAvailable)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'qr'),
              child: const Text('Show QR codes'),
            ),
        ],
      ),
    );
    if (option == 'file') {
      await LocalFiles.share(
        'ghostthread.ghostshare',
        'application/octet-stream',
        Uint8List.fromList(utf8.encode(payload)),
        origin: origin,
      );
    } else if (option == 'qr' && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (_) => _ShareCodes(frames: ShareQrFrames.split(ascii)),
      );
    }
  } on Object {
    if (context.mounted) {
      _notice(context, 'Could not create the private share.');
    }
  }
}

Future<void> importPrivateShare(BuildContext context, WidgetRef ref) async {
  final share = ref.read(shareServiceProvider);
  final storage = ref.read(storageServiceProvider);
  final sync = ref.read(settingsProvider).syncEnabled
      ? SyncService(storage)
      : null;
  try {
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Import a private thought'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'file'),
            child: const Text('Choose encrypted file'),
          ),
          if (supportsQrCamera)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'qr'),
              child: const Text('Scan QR codes'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'paste'),
            child: const Text('Paste encrypted text'),
          ),
        ],
      ),
    );
    if (mode == null || !context.mounted) return;
    final String? payload;
    switch (mode) {
      case 'file':
        final bytes = await LocalFiles.pick(['ghostshare']);
        payload = bytes == null ? null : utf8.decode(bytes);
      case 'qr':
        payload = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const _ScanShare(),
        );
      default:
        payload = await askForText(
          context,
          title: 'Paste encrypted share',
          label: 'Encrypted text',
          limit: 60000,
        );
    }
    if (payload == null || !context.mounted) return;
    final paired = payload.trim().startsWith(ShareService.pairedPrefix);
    final passphrase = paired
        ? null
        : await askPassphraseDialog(
            context,
            title: 'Unlock the thought',
            message: 'Enter the passphrase from the sender.',
            actionLabel: 'Unlock',
          );
    if (!paired && passphrase == null) return;
    final result = await share.readPayload(
      payload,
      passphrase: passphrase,
      sync: sync,
    );
    await storage.saveCapture(result.thread, result.media);
    if (context.mounted) _notice(context, 'Thought imported.');
  } on Object {
    if (context.mounted) _notice(context, 'Could not open this private share.');
  }
}

class _ShareCodes extends StatefulWidget {
  const _ShareCodes({required this.frames});
  final List<String> frames;
  @override
  State<_ShareCodes> createState() => _ShareCodesState();
}

class _ShareCodesState extends State<_ShareCodes> {
  int _index = 0;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Share QR ${_index + 1} of ${widget.frames.length}'),
    content: SizedBox(width: 300, child: LocalQr(data: widget.frames[_index])),
    actions: [
      if (_index > 0)
        TextButton(
          onPressed: () => setState(() => _index--),
          child: const Text('Previous'),
        ),
      if (_index + 1 < widget.frames.length)
        FilledButton(
          onPressed: () => setState(() => _index++),
          child: const Text('Next'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  );
}

class _ScanShare extends StatefulWidget {
  const _ScanShare();
  @override
  State<_ScanShare> createState() => _ScanShareState();
}

class _ScanShareState extends State<_ScanShare> {
  final _frames = ShareQrFrames();
  bool _busy = false;
  String? _error;

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await scanLocalQr();
      if (!mounted) return;
      if (code == null) {
        setState(() => _error = 'No QR code was read.');
      } else {
        final complete = _frames.accept(code);
        if (complete != null) {
          Navigator.pop(context, utf8.decode(decodeToken(complete)));
        }
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'This QR does not match the current share.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Scan a share'),
    content: Text(
      _error ??
          (_frames.total == null
              ? 'Scan the first GhostThread QR code.'
              : '${_frames.count} of ${_frames.total} codes received.'),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _scan,
        child: const Text('Scan code'),
      ),
    ],
  );
}

Rect? _origin(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
}

void _notice(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
