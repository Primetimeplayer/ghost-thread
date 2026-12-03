import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'lan_transport.dart';
import 'pairing.dart';
import 'sync_cipher.dart';
import 'sync_service.dart';

bool get supportsLan => true;
LanTransport openLan(SyncService service) => _LocalLan(service);

bool isPrivateAddress(InternetAddress address) {
  if (address.type != InternetAddressType.IPv4) return false;
  final bytes = address.rawAddress;
  return bytes[0] == 10 ||
      bytes[0] == 127 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168) ||
      (bytes[0] == 169 && bytes[1] == 254);
}

class _LocalLan implements LanTransport {
  _LocalLan(this.service);
  final SyncService service;
  static const _discovery = MethodChannel('ghostthread/lan_discovery');
  static const _challengeLimit = 1024;
  final _sockets = <Socket>{};
  ServerSocket? _server;
  bool _enabled = false;

  @override
  Future<({List<String> addresses, int port})> start() async {
    await stop();
    _enabled = true;
    final id = await service.identity();
    if (!_enabled) throw StateError('LAN sync is off.');
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    if (!_enabled) {
      await server.close();
      throw StateError('LAN sync is off.');
    }
    _server = server;
    server.listen((socket) {
      if (!_enabled ||
          !isPrivateAddress(socket.remoteAddress) ||
          _sockets.length >= 4) {
        socket.destroy();
      } else {
        unawaited(_receive(socket, id));
      }
    });
    try {
      await _discovery.invokeMethod<void>('publish', {
        'id': id,
        'port': server.port,
      });
    } on MissingPluginException {
      // Desktop clients can use an explicit local IP and port.
    } on PlatformException {
      // A local firewall can block discovery while direct local sync still works.
    }
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final addresses = interfaces
        .expand((network) => network.addresses)
        .where(isPrivateAddress)
        .map((address) => address.address)
        .toSet()
        .toList();
    return (addresses: addresses, port: server.port);
  }

  @override
  Future<List<LanPeerAddress>> discover() async {
    if (!_enabled) throw StateError('LAN sync is off.');
    try {
      final rows = await _discovery.invokeListMethod<Object?>('discover') ?? [];
      final localId = await service.identity();
      final paired = (await service.peers()).map((peer) => peer.id).toSet();
      final found = <String, LanPeerAddress>{};
      for (final item in rows) {
        if (item is! Map) continue;
        final id = item['id'];
        final host = item['address'];
        final port = item['port'];
        final address = host is String ? InternetAddress.tryParse(host) : null;
        if (id is String &&
            id != localId &&
            paired.contains(id) &&
            address != null &&
            isPrivateAddress(address) &&
            port is int &&
            port >= 1 &&
            port <= 65535) {
          found[id] = LanPeerAddress(id, host as String, port);
        }
      }
      return found.values.toList();
    } on MissingPluginException {
      return [];
    } on PlatformException {
      return [];
    }
  }

  Future<void> _receive(Socket socket, String id) async {
    _sockets.add(socket);
    final connection = _Frames(socket);
    try {
      final session = randomToken();
      await connection.write(utf8.encode(jsonEncode(['GTL1', id, session])));
      final request = SyncPacket.decode(
        await connection.read(SyncPacket.maxBytes),
      );
      if (!_enabled) return;
      await service.acceptPacket(
        request,
        SyncPurpose.request,
        session: session,
      );
      final peer = await service.peer(request.sender);
      if (!_enabled || peer == null) return;
      final response = await service.packetFor(
        peer,
        SyncPurpose.response,
        session,
      );
      if (_enabled) await connection.write(response.encode());
    } on Object {
      // Close malformed, unauthenticated, or timed-out connections quietly.
    } finally {
      _sockets.remove(socket);
      await connection.close();
    }
  }

  @override
  Future<int> sync(LanPeerAddress target) async {
    if (!_enabled) throw StateError('LAN sync is off.');
    final address = InternetAddress.tryParse(target.address);
    if (address == null ||
        !isPrivateAddress(address) ||
        target.port < 1 ||
        target.port > 65535) {
      throw const FormatException(
        'Use a private IPv4 address and a valid port.',
      );
    }
    final peer = await service.peer(target.id);
    if (peer == null) {
      throw const FormatException('Pair with this device first.');
    }
    final socket = await Socket.connect(
      address,
      target.port,
      timeout: const Duration(seconds: 5),
    );
    _sockets.add(socket);
    final connection = _Frames(socket);
    try {
      final challenge = jsonDecode(
        utf8.decode(await connection.read(_challengeLimit)),
      );
      if (!_enabled ||
          challenge is! List ||
          challenge.length != 3 ||
          challenge[0] != 'GTL1' ||
          challenge[1] != peer.id ||
          !validDeviceId(challenge[2])) {
        throw const FormatException(
          'The local device did not match this pairing.',
        );
      }
      final session = challenge[2] as String;
      await connection.write(
        (await service.packetFor(peer, SyncPurpose.request, session)).encode(),
      );
      final reply = SyncPacket.decode(
        await connection.read(SyncPacket.maxBytes),
      );
      if (!_enabled) throw StateError('LAN sync is off.');
      return await service.acceptPacket(
        reply,
        SyncPurpose.response,
        session: session,
      );
    } finally {
      _sockets.remove(socket);
      await connection.close();
    }
  }

  @override
  Future<void> stop() async {
    _enabled = false;
    final server = _server;
    _server = null;
    await server?.close();
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
    _sockets.clear();
    if (server != null) {
      try {
        await _discovery.invokeMethod<void>('stop');
      } on MissingPluginException {
        // Direct address entry is available on this platform.
      } on PlatformException {
        // The socket has already closed.
      }
    }
  }
}

class _Frames {
  _Frames(this.socket) : _chunks = StreamIterator(socket);
  final Socket socket;
  final StreamIterator<Uint8List> _chunks;
  Uint8List _buffer = Uint8List(0);
  int _cursor = 0;
  static const _timeout = Duration(seconds: 15);

  Future<Uint8List> read(int limit) async {
    final timer = Stopwatch()..start();
    final prefix = await _readExact(4, timer);
    final length = ByteData.sublistView(prefix).getUint32(0);
    if (length <= 0 || length > limit) {
      throw const FormatException('Invalid LAN frame length.');
    }
    return _readExact(length, timer);
  }

  Future<Uint8List> _readExact(int length, Stopwatch timer) async {
    final frame = Uint8List(length);
    var written = 0;
    while (written < length) {
      if (_cursor == _buffer.length) {
        final remaining = _timeout - timer.elapsed;
        if (remaining <= Duration.zero ||
            !await _chunks.moveNext().timeout(remaining)) {
          throw const FormatException('Unexpected end of LAN transfer.');
        }
        _buffer = _chunks.current;
        _cursor = 0;
      }
      final count = (length - written).clamp(0, _buffer.length - _cursor);
      frame.setRange(written, written + count, _buffer, _cursor);
      written += count;
      _cursor += count;
    }
    return frame;
  }

  Future<void> write(List<int> data) async {
    if (data.isEmpty || data.length > SyncPacket.maxBytes) {
      throw const FormatException('Invalid LAN frame length.');
    }
    final prefix = ByteData(4)..setUint32(0, data.length);
    socket.add(prefix.buffer.asUint8List());
    socket.add(data);
    await socket.flush().timeout(_timeout);
  }

  Future<void> close() async {
    socket.destroy();
    await _chunks.cancel();
  }
}
