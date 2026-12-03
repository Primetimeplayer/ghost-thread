import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

String encodeKey(List<int> data) => base64Url.encode(data).replaceAll('=', '');

List<int> decodeToken(String token) =>
    base64Url.decode(base64Url.normalize(token));

List<int> decodeKey(Object? data, int length) {
  if (data is! String ||
      !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(data) ||
      data.length != (length * 8 + 5) ~/ 6) {
    throw const FormatException('Invalid pairing or encryption data.');
  }
  final bytes = decodeToken(data);
  if (bytes.length != length || encodeKey(bytes) != data) {
    throw const FormatException('Invalid pairing or encryption data.');
  }
  return bytes;
}

String randomToken([int length = 16]) {
  final random = Random.secure();
  return encodeKey(List<int>.generate(length, (_) => random.nextInt(256)));
}

bool validDeviceId(Object? value) {
  if (value is! String || value.length != 22) return false;
  try {
    decodeKey(value, 16);
    return true;
  } on FormatException {
    return false;
  }
}

class SyncPeer {
  const SyncPeer({
    required this.id,
    required this.name,
    required this.key,
    required this.pairedAt,
    this.lastSync,
  });

  final String id;
  final String name;
  final String key;
  final DateTime pairedAt;
  final DateTime? lastSync;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'key': key,
    'pairedAt': pairedAt.toUtc().toIso8601String(),
    'lastSync': lastSync?.toUtc().toIso8601String(),
  };

  factory SyncPeer.fromMap(Map<String, dynamic> row) => SyncPeer(
    id: row['id'] as String,
    name: row['name'] as String,
    key: row['key'] as String,
    pairedAt: DateTime.parse(row['pairedAt'] as String),
    lastSync: DateTime.tryParse(row['lastSync'] as String? ?? ''),
  );

  SyncPeer synced(DateTime time) => SyncPeer(
    id: id,
    name: name,
    key: key,
    pairedAt: pairedAt,
    lastSync: time,
  );
}

class PairingOffer {
  PairingOffer._(this.data, this._ephemeral);

  static const lifetime = Duration(minutes: 5);
  final List<Object> data;
  final SimpleKeyPair _ephemeral;
  bool _used = false;

  String get code => _encode('GTP1.', data);
  String get nonce => data[1] as String;

  static Future<PairingOffer> create(String deviceId, {DateTime? now}) async {
    if (!validDeviceId(deviceId)) {
      throw const FormatException('Invalid device.');
    }
    final key = await X25519().newKeyPair();
    final public = await key.extractPublicKey();
    return PairingOffer._([
      deviceId,
      randomToken(),
      (now ?? DateTime.now()).add(lifetime).millisecondsSinceEpoch ~/ 1000,
      encodeKey(public.bytes),
      randomToken(32),
    ], key);
  }

  Future<SyncPeer> finish(String response, String name, {DateTime? now}) async {
    final at = now ?? DateTime.now();
    _checkOffer(data, at);
    final reply = _decode('GTR1.', response, 4);
    if (_used ||
        !validDeviceId(reply[0]) ||
        reply[0] == data[0] ||
        reply[1] != nonce) {
      throw const FormatException(
        'This response does not belong to the current invitation.',
      );
    }
    final transcript = _transcript(data, reply.take(3));
    final key = await _derive(
      _ephemeral,
      decodeKey(reply[2], 32),
      decodeKey(data[4], 32),
      transcript,
    );
    final expected = await _proof(key, transcript);
    if (_used || Mac(decodeKey(reply[3], 32)) != expected) {
      throw const FormatException('Pairing authentication failed.');
    }
    _used = true;
    return SyncPeer(
      id: reply[0] as String,
      name: _peerName(name),
      pairedAt: at,
      key: encodeKey(await key.extractBytes()),
    );
  }

  static Future<({SyncPeer peer, String response})> accept(
    String code,
    String ownId,
    String name, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final invite = _decode('GTP1.', code, 5);
    _checkOffer(invite, at);
    if (!validDeviceId(ownId) || ownId == invite[0]) {
      throw const FormatException('Use this invitation on another device.');
    }
    final ephemeral = await X25519().newKeyPair();
    final reply = <Object>[
      ownId,
      invite[1]!,
      encodeKey((await ephemeral.extractPublicKey()).bytes),
    ];
    final transcript = _transcript(invite, reply);
    final key = await _derive(
      ephemeral,
      decodeKey(invite[3], 32),
      decodeKey(invite[4], 32),
      transcript,
    );
    final proof = await _proof(key, transcript);
    return (
      peer: SyncPeer(
        id: invite[0] as String,
        name: _peerName(name),
        pairedAt: at,
        key: encodeKey(await key.extractBytes()),
      ),
      response: _encode('GTR1.', [...reply, encodeKey(proof.bytes)]),
    );
  }

  static String _peerName(String raw) {
    final name = String.fromCharCodes(
      raw.trim().runes.where((point) => point >= 32 && point != 127).take(48),
    );
    return name.isEmpty ? 'Paired device' : name;
  }

  static void _checkOffer(List<Object?> invite, DateTime moment) {
    final expiry = invite[2];
    final now = moment.millisecondsSinceEpoch ~/ 1000;
    if (!validDeviceId(invite[0]) ||
        !validDeviceId(invite[1]) ||
        expiry is! int ||
        expiry <= now ||
        expiry > now + lifetime.inSeconds + 30) {
      throw const FormatException(
        'The pairing invitation is invalid or expired.',
      );
    }
  }

  static List<int> _transcript(List<Object?> offer, Iterable<Object?> reply) =>
      utf8.encode(
        jsonEncode(['GhostThread pairing v1', ...offer.take(4), ...reply]),
      );

  static Future<SecretKey> _derive(
    SimpleKeyPair local,
    List<int> public,
    List<int> secret,
    List<int> transcript,
  ) async {
    final shared = await X25519().sharedSecretKey(
      keyPair: local,
      remotePublicKey: SimplePublicKey(public, type: KeyPairType.x25519),
    );
    if ((await shared.extractBytes()).every((byte) => byte == 0)) {
      throw const FormatException('Invalid public key.');
    }
    return Hkdf(
      hmac: Hmac.sha256(),
      outputLength: 32,
    ).deriveKey(secretKey: shared, nonce: secret, info: transcript);
  }

  static Future<Mac> _proof(SecretKey key, List<int> transcript) =>
      Hmac.sha256().calculateMac([0x50, ...transcript], secretKey: key);

  static String _encode(String prefix, List<Object> fields) =>
      '$prefix${encodeKey(utf8.encode(jsonEncode(fields)))}';

  static List<Object?> _decode(String prefix, String text, int length) {
    final input = text.trim();
    if (!input.startsWith(prefix) || input.length > 300) {
      throw const FormatException('This is not a GhostThread pairing code.');
    }
    final decoded = jsonDecode(
      utf8.decode(decodeToken(input.substring(prefix.length))),
    );
    if (decoded is! List || decoded.length != length) {
      throw const FormatException('Invalid pairing code.');
    }
    return List<Object?>.of(decoded);
  }
}
