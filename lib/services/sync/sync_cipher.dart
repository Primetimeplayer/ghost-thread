import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'pairing.dart';

enum SyncPurpose { file, request, response, share }

class SyncPacket {
  const SyncPacket({
    required this.purpose,
    required this.sender,
    required this.recipient,
    required this.session,
    required this.nonce,
    required this.cipherText,
    required this.tag,
  });

  static const maxBytes = 64 * 1024 * 1024;
  final SyncPurpose purpose;
  final String sender;
  final String recipient;
  final String session;
  final String nonce;
  final String cipherText;
  final String tag;

  Object get header => [
    'GhostThread sync v1',
    purpose.name,
    sender,
    recipient,
    session,
  ];
  Uint8List encode() => Uint8List.fromList(
    utf8.encode(jsonEncode([header, nonce, cipherText, tag])),
  );

  factory SyncPacket.decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException('Invalid sync packet size.');
    }
    final rows = jsonDecode(utf8.decode(bytes));
    if (rows is! List ||
        rows.length != 4 ||
        rows[0] is! List ||
        rows.skip(1).any((item) => item is! String)) {
      throw const FormatException('Malformed sync packet.');
    }
    final header = rows[0] as List;
    if (header.length != 5 ||
        header[0] != 'GhostThread sync v1' ||
        header[1] is! String ||
        !validDeviceId(header[2]) ||
        !validDeviceId(header[3]) ||
        !validDeviceId(header[4]) ||
        header[2] == header[3]) {
      throw const FormatException('Invalid sync header.');
    }
    return SyncPacket(
      purpose: SyncPurpose.values.byName(header[1] as String),
      sender: header[2] as String,
      recipient: header[3] as String,
      session: header[4] as String,
      nonce: rows[1] as String,
      cipherText: rows[2] as String,
      tag: rows[3] as String,
    );
  }
}

abstract final class SyncCipher {
  static Future<SyncPacket> seal({
    required String localId,
    required SyncPeer peer,
    required SyncPurpose purpose,
    required String session,
    required Map<String, dynamic> contents,
  }) async {
    final header = [
      'GhostThread sync v1',
      purpose.name,
      localId,
      peer.id,
      session,
    ];
    final clear = utf8.encode(jsonEncode(contents));
    if (clear.length > SyncPacket.maxBytes * 3 ~/ 4 - 1024) {
      throw const FormatException(
        'This transfer exceeds the sync file size limit.',
      );
    }
    final cipher = AesGcm.with256bits();
    final box = await cipher.encrypt(
      clear,
      secretKey: await _key(peer, purpose, localId, peer.id),
      aad: utf8.encode(jsonEncode(header)),
    );
    return SyncPacket(
      purpose: purpose,
      sender: localId,
      recipient: peer.id,
      session: session,
      nonce: encodeKey(box.nonce),
      cipherText: base64Url.encode(box.cipherText),
      tag: encodeKey(box.mac.bytes),
    );
  }

  static Future<Map<String, dynamic>> open({
    required SyncPacket packet,
    required String localId,
    required SyncPeer peer,
    required SyncPurpose purpose,
    String? session,
  }) async {
    if (packet.recipient != localId ||
        packet.sender != peer.id ||
        packet.purpose != purpose ||
        (session != null && packet.session != session)) {
      throw const FormatException(
        'This packet is for a different paired session.',
      );
    }
    final box = SecretBox(
      base64Url.decode(packet.cipherText),
      nonce: decodeKey(packet.nonce, 12),
      mac: Mac(decodeKey(packet.tag, 16)),
    );
    final clear = await AesGcm.with256bits().decrypt(
      box,
      secretKey: await _key(peer, purpose, peer.id, localId),
      aad: utf8.encode(jsonEncode(packet.header)),
    );
    final decoded = jsonDecode(utf8.decode(clear));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid sync data.');
    }
    return decoded;
  }

  static Future<SecretKey> _key(
    SyncPeer peer,
    SyncPurpose purpose,
    String sender,
    String recipient,
  ) => Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(decodeKey(peer.key, 32)),
    nonce: utf8.encode('GhostThread AES-256-GCM v1'),
    info: utf8.encode(jsonEncode([purpose.name, sender, recipient])),
  );
}
