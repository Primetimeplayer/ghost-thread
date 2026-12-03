import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/local_files.dart';
import '../services/sync/lan_transport.dart';
import '../services/sync/pairing.dart';
import '../services/sync/sync_service.dart';
import '../widgets/local_qr.dart';
import '../widgets/text_entry_dialog.dart';

class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  late final SyncService _service;
  late final LanTransport _lan;
  List<SyncPeer> _peers = [];
  List<LanPeerAddress> _discovered = [];
  ({List<String> addresses, int port})? _endpoint;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _service = SyncService(ref.read(storageServiceProvider));
    _lan = LanTransport.create(_service);
    if (ref.read(settingsProvider).syncEnabled) _loadPeers();
  }

  @override
  void dispose() {
    unawaited(_lan.stop());
    super.dispose();
  }

  Future<void> _loadPeers() async {
    final peers = await _service.peers();
    if (mounted) setState(() => _peers = peers);
  }

  Future<void> _run(
    Future<void> Function() work, {
    String failure = 'Could not complete the transfer.',
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      await _loadPeers();
    } on Object {
      _message(failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _hostPairing() => _run(
    () async {
      final offer = await PairingOffer.create(await _service.identity());
      if (!mounted) return;
      final step = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Pair another device'),
          content: _QrView(
            code: offer.code,
            instruction: 'On the other device, choose Use an invitation. This code expires in five minutes.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enter response'),
            ),
          ],
        ),
      );
      if (!mounted || step != true) return;
      final reply = await _readCode('Pairing response');
      if (!mounted || reply == null) return;
      final label = await askForText(
        context,
        title: 'Name this device',
        label: 'Device name',
      );
      if (label == null) return;
      await _service.savePeer(await offer.finish(reply, label));
      _message('Device paired.');
    },
    failure: 'Pairing failed. Check the response or create a fresh invitation.',
  );

  Future<void> _joinPairing() => _run(() async {
    final invitation = await _readCode('Pairing invitation');
    if (!mounted || invitation == null) return;
    final label = await askForText(
      context,
      title: 'Name the inviting device',
      label: 'Device name',
    );
    if (label == null) return;
    final result = await PairingOffer.accept(
      invitation,
      await _service.identity(),
      label,
    );
    if (!mounted) return;
    await _service.savePeer(result.peer);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pairing response'),
        content: _QrView(
          code: result.response,
          instruction: 'Scan or enter this response on the inviting device.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }, failure: 'Could not use that invitation. Check the code or its expiry.');

  Future<String?> _readCode(String title) async {
    final method = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          if (supportsQrCamera)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Scan QR'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Paste code'),
          ),
        ],
      ),
    );
    if (method == null || !mounted) return null;
    if (method) {
      final code = await scanLocalQr();
      if (code == null) _message('No QR code was read.');
      return code;
    }
    return askForText(context, title: title, label: 'Pairing code', limit: 300);
  }

  Future<void> _unpair(SyncPeer peer) => _run(() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Unpair ${peer.name}?'),
        content: const Text(
          'Pair again to open new transfers from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Unpair'),
          ),
        ],
      ),
    );
    if (agreed == true) {
      await _service.unpair(peer.id);
      if (mounted) {
        setState(() => _discovered.removeWhere((item) => item.id == peer.id));
      }
    }
  });

  Future<void> _export(SyncPeer peer, Rect? origin) => _run(() async {
    final bytes = await _service.exportFile(peer);
    await LocalFiles.share(
      'ghostthread.ghostsync',
      'application/octet-stream',
      bytes,
      origin: origin,
    );
  });

  Future<void> _import() => _run(() async {
    final file = await LocalFiles.pick(['ghostsync']);
    if (file != null) {
      final changed = await _service.importFile(file);
      _message(
        changed == 1 ? 'One thought updated.' : '$changed thoughts updated.',
      );
      if (mounted) ref.invalidate(activeThreadsProvider);
    }
  });

  Future<void> _listen() => _run(() async {
    final endpoint = await _lan.start();
    if (mounted) setState(() => _endpoint = endpoint);
  }, failure: 'Could not start local network sync.');

  Future<void> _stopLan() async {
    await _lan.stop();
    if (mounted) {
      setState(() {
        _endpoint = null;
        _discovered = [];
      });
    }
  }

  Future<void> _discover() => _run(() async {
    final addresses = await _lan.discover();
    if (mounted) setState(() => _discovered = addresses);
    if (addresses.isEmpty) _message('No paired devices found on this network.');
  });

  Future<void> _sync(LanPeerAddress peer) => _run(
    () async {
      final changed = await _lan.sync(peer);
      if (mounted) ref.invalidate(activeThreadsProvider);
      _message(
        changed == 1 ? 'One thought updated.' : '$changed thoughts updated.',
      );
    },
    failure: 'Could not sync with the paired device. Check its address and open its Sync screen.',
  );

  Future<void> _direct(SyncPeer peer) async {
    final ip = await askForText(
      context,
      title: 'Connect to ${peer.name}',
      label: 'Private IPv4 address and port',
      limit: 28,
    );
    if (ip == null) return;
    final parts = ip.split(':');
    final port = parts.length == 2 ? int.tryParse(parts.last) : null;
    if (port == null) {
      _message('Enter the address and port shown on the other device.');
      return;
    }
    await _sync(LanPeerAddress(peer.id, parts.first, port));
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          SwitchListTile(
            title: const Text('Encrypted device sync'),
            subtitle: const Text('Pair with your own devices'),
            value: settings.syncEnabled,
            onChanged: _busy
                ? null
                : (value) async {
                    final latest = ref.read(settingsProvider);
                    await notifier.replace(latest.copyWith(syncEnabled: value));
                    if (value) {
                      await _loadPeers();
                    } else {
                      await _stopLan();
                    }
                  },
          ),
          if (settings.syncEnabled) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: _busy ? null : _hostPairing,
                  child: const Text('Show an invitation'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _joinPairing,
                  child: const Text('Use an invitation'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _import,
                  icon: const Icon(Icons.file_open),
                  label: const Text('Import sync file'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Paired devices',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_peers.isEmpty)
              const ListTile(title: Text('No paired devices')),
            for (final peer in _peers)
              Builder(
                builder: (itemContext) => ListTile(
                  title: Text(peer.name),
                  subtitle: Text(
                    peer.lastSync == null
                        ? 'No transfers yet'
                        : 'Last sync ${DateFormat.yMMMd().add_jm().format(peer.lastSync!.toLocal())}',
                  ),
                  trailing: PopupMenuButton<String>(
                    enabled: !_busy,
                    onSelected: (action) {
                      switch (action) {
                        case 'export':
                          final box = itemContext.findRenderObject();
                          final origin = box is RenderBox
                              ? box.localToGlobal(Offset.zero) & box.size
                              : null;
                          _export(peer, origin);
                        case 'direct':
                          _direct(peer);
                        case 'unpair':
                          _unpair(peer);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'export',
                        child: Text('Export encrypted sync file'),
                      ),
                      if (_endpoint != null)
                        const PopupMenuItem(
                          value: 'direct',
                          child: Text('Connect by address'),
                        ),
                      const PopupMenuItem(
                        value: 'unpair',
                        child: Text('Unpair'),
                      ),
                    ],
                  ),
                ),
              ),
            if (LanTransport.supported) ...[
              const Divider(),
              SwitchListTile(
                title: const Text('Local network sync'),
                subtitle: const Text(
                  'Connect while the Sync screen is open on both devices',
                ),
                value: settings.lanSyncEnabled,
                onChanged: _busy
                    ? null
                    : (value) async {
                        await notifier.replace(
                          ref
                              .read(settingsProvider)
                              .copyWith(lanSyncEnabled: value),
                        );
                        if (!value) await _stopLan();
                      },
              ),
              if (settings.lanSyncEnabled && _endpoint == null)
                FilledButton.tonal(
                  onPressed: _busy ? null : _listen,
                  child: const Text('Start LAN session'),
                ),
              if (_endpoint case final endpoint?) ...[
                ListTile(
                  title: const Text('This device’s address'),
                  subtitle: SelectableText(
                    endpoint.addresses
                        .map((address) => '$address:${endpoint.port}')
                        .join('\n'),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: _busy ? null : _discover,
                      child: const Text('Find paired devices'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _stopLan,
                      child: const Text('Stop LAN session'),
                    ),
                  ],
                ),
                for (final found in _discovered)
                  ListTile(
                    title: Text(
                      _peers
                              .where((peer) => peer.id == found.id)
                              .firstOrNull
                              ?.name ??
                          'Paired device',
                    ),
                    subtitle: Text('${found.address}:${found.port}'),
                    trailing: FilledButton(
                      onPressed: _busy ? null : () => _sync(found),
                      child: const Text('Sync now'),
                    ),
                  ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _QrView extends StatelessWidget {
  const _QrView({required this.code, required this.instruction});
  final String code;
  final String instruction;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: SizedBox(
      width: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(instruction),
          const SizedBox(height: 8),
          LocalQr(data: code),
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Copy code'),
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
          ),
        ],
      ),
    ),
  );
}
