import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/models/ghost_thread.dart';
import 'package:ghost_thread/models/thread_attachment.dart';
import 'package:ghost_thread/services/crypto_service.dart';
import 'package:ghost_thread/services/private_store.dart';
import 'package:ghost_thread/services/share_service.dart';
import 'package:ghost_thread/services/storage_service.dart';
import 'package:ghost_thread/services/sync/lan_transport.dart';
import 'package:ghost_thread/services/sync/lan_transport_io.dart';
import 'package:ghost_thread/services/sync/pairing.dart';
import 'package:ghost_thread/services/sync/qr_code.dart';
import 'package:ghost_thread/services/sync/sync_cipher.dart';
import 'package:ghost_thread/services/sync/sync_service.dart';
import 'package:ghost_thread/services/sync/thread_merge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final at = DateTime.utc(2026, 9, 3, 10);
  final alice = encodeKey(List.filled(16, 1));
  final bob = encodeKey(List.filled(16, 2));
  final event = encodeKey(List.filled(16, 3));

  Future<(SyncPeer, SyncPeer)> pair([String? first, String? second]) async {
    final invitation = await PairingOffer.create(first ?? alice, now: at);
    final accepted = await PairingOffer.accept(
      invitation.code,
      second ?? bob,
      'Alice',
      now: at,
    );
    return (
      await invitation.finish(accepted.response, 'Bob', now: at),
      accepted.peer,
    );
  }

  test(
    'X25519 and HKDF derive matching keys, and an invitation is single use',
    () async {
      final invitation = await PairingOffer.create(alice, now: at);
      final accepted = await PairingOffer.accept(
        invitation.code,
        bob,
        'Alice',
        now: at,
      );
      final peer = await invitation.finish(accepted.response, 'Bob', now: at);
      expect(peer.id, bob);
      expect(peer.key, accepted.peer.key);
      await expectLater(
        invitation.finish(accepted.response, 'Bob', now: at),
        throwsFormatException,
      );
    },
  );

  test(
    'pairing rejects expiry, self-pairing and a modified authentication proof',
    () async {
      final invite = await PairingOffer.create(alice, now: at);
      await expectLater(
        PairingOffer.accept(
          invite.code,
          bob,
          'B',
          now: at.add(const Duration(minutes: 6)),
        ),
        throwsFormatException,
      );
      await expectLater(
        PairingOffer.accept(invite.code, alice, 'A', now: at),
        throwsFormatException,
      );
      final accepted = await PairingOffer.accept(
        invite.code,
        bob,
        'B',
        now: at,
      );
      final rows = jsonDecode(
        utf8.decode(decodeToken(accepted.response.substring(5))),
      ) as List;
      rows[3] = encodeKey(List.filled(32, 4));
      await expectLater(
        invite.finish(
          'GTR1.${encodeKey(utf8.encode(jsonEncode(rows)))}',
          'B',
          now: at,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'encrypted packets authenticate direction, purpose, contents and session',
    () async {
      final (toBob, toAlice) = await pair();
      final sealed = await SyncCipher.seal(
        localId: alice,
        peer: toBob,
        purpose: SyncPurpose.request,
        session: event,
        contents: {'thought': 'secret message'},
      );
      final packet = SyncPacket.decode(sealed.encode());
      expect(utf8.decode(packet.encode()), isNot(contains('secret message')));
      expect(
        await SyncCipher.open(
          packet: packet,
          localId: bob,
          peer: toAlice,
          purpose: SyncPurpose.request,
          session: event,
        ),
        {'thought': 'secret message'},
      );
      await expectLater(
        SyncCipher.open(
          packet: packet,
          localId: bob,
          peer: toAlice,
          purpose: SyncPurpose.response,
          session: event,
        ),
        throwsFormatException,
      );
      await expectLater(
        SyncCipher.open(
          packet: packet,
          localId: bob,
          peer: toAlice,
          purpose: SyncPurpose.request,
          session: randomToken(),
        ),
        throwsFormatException,
      );
      final wrongMac = SyncPacket(
        purpose: packet.purpose,
        sender: packet.sender,
        recipient: packet.recipient,
        session: packet.session,
        nonce: packet.nonce,
        cipherText: packet.cipherText,
        tag: encodeKey(List.filled(16, 0)),
      );
      await expectLater(
        SyncCipher.open(
          packet: wrongMac,
          localId: bob,
          peer: toAlice,
          purpose: SyncPurpose.request,
          session: event,
        ),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    },
  );

  test('merge selects the newer edit and unions notes deterministically', () {
    final first = GhostThread(
      id: 'a',
      content: 'first',
      createdAt: at,
      notes: [ThreadNote(id: '1', text: 'one', at: at)],
    );
    final second = first.copyWith(
      content: 'second',
      updatedAt: at.add(const Duration(hours: 1)),
      notes: [ThreadNote(id: '2', text: 'two', at: at)],
    );
    final merge = ThreadMerge.merge(first, second);
    expect(merge.content, 'second');
    expect(merge.notes.map((note) => note.id), ['1', '2']);
    expect(ThreadMerge.merge(second, first).toJson(), merge.toJson());
  });

  test(
    'deletion removes private fields and a kill is sticky across newer edits',
    () {
      final live = GhostThread(
        id: 'a',
        content: 'live',
        createdAt: at,
        updatedAt: at.add(const Duration(days: 3)),
      );
      final killed = live.copyWith(
        isActive: false,
        updatedAt: at.add(const Duration(days: 1)),
      );
      expect(ThreadMerge.merge(live, killed).isActive, isFalse);
      final deletion = killed.deleted(at.add(const Duration(days: 2)));
      final merged = ThreadMerge.merge(live, deletion);
      expect(merged.deletedAt, deletion.deletedAt);
      expect(merged.content, isEmpty);
    },
  );

  test('paired stores exchange files, merge notes and attachments, and reject replay and unpair', () async {
    final base = await Directory.systemTemp.createTemp('ghost-sync-');
    addTearDown(() => base.delete(recursive: true));
    final a = await Directory('${base.path}/a').create();
    final b = await Directory('${base.path}/b').create();
    final storageA = StorageService(
      await PrivateStore.open(
        testDirectory: a.path,
        testKey: List.filled(32, 1),
      ),
    );
    final storageB = StorageService(
      await PrivateStore.open(
        testDirectory: b.path,
        testKey: List.filled(32, 2),
      ),
    );
    final syncA = SyncService(storageA);
    final syncB = SyncService(storageB);
    final (peerB, peerA) = await pair(
      await syncA.identity(),
      await syncB.identity(),
    );
    await syncA.savePeer(peerB);
    await syncB.savePeer(peerA);
    const photo = ThreadAttachment(
      id: 'photo',
      kind: AttachmentKind.photo,
      mimeType: 'image/jpeg',
    );
    final thought = GhostThread(
      id: 'thread',
      content: 'First thought',
      createdAt: at,
      attachments: [photo],
    );
    await storageA.saveCapture(thought, [
      AttachmentData(photo, Uint8List.fromList([1, 2, 3])),
    ]);
    final file = await syncA.exportFile(peerB);
    expect(await syncB.importFile(file), 1);
    expect(await syncB.importFile(file), 0);
    expect(await storageB.readAttachment('photo'), [1, 2, 3]);

    await storageB.mutateThread(
      thought.id,
      (value) => value.copyWith(
        content: 'Later edit',
        updatedAt: at.add(const Duration(days: 1)),
        notes: [ThreadNote(id: 'note', text: 'a note', at: at)],
      ),
    );
    final response = await syncB.exportFile(peerA);
    expect(await syncA.importFile(response), 1);
    expect((await storageA.getThread(thought.id))?.content, 'Later edit');
    expect((await storageA.getThread(thought.id))?.notes.single.text, 'a note');

    await storageA.permanentlyDelete(
      thought.id,
      now: at.add(const Duration(days: 2)),
    );
    await syncB.importFile(await syncA.exportFile(peerB));
    expect(await storageB.getThread(thought.id), isNull);
    expect(await storageB.readAttachment('photo'), isNull);
    await syncB.unpair(peerA.id);
    await expectLater(syncB.importFile(file), throwsFormatException);
  });

  test(
    'two local sockets exchange authenticated encrypted snapshots',
    () async {
      final base = await Directory.systemTemp.createTemp('ghost-lan-');
      addTearDown(() => base.delete(recursive: true));
      Future<SyncService> open(String name) async {
        final directory = await Directory('${base.path}/$name').create();
        return SyncService(
          StorageService(
            await PrivateStore.open(
              testDirectory: directory.path,
              testKey: List.filled(32, name.codeUnitAt(0)),
            ),
          ),
        );
      }

      final first = await open('a');
      final second = await open('b');
      final (remote, local) = await pair(
        await first.identity(),
        await second.identity(),
      );
      await first.savePeer(remote);
      await second.savePeer(local);
      await first.storage.saveThread(
        GhostThread(id: 'from-a', content: 'from A', createdAt: at),
      );
      await second.storage.saveThread(
        GhostThread(id: 'from-b', content: 'from B', createdAt: at),
      );
      final left = LanTransport.create(first);
      final right = LanTransport.create(second);
      addTearDown(left.stop);
      addTearDown(right.stop);
      final end = await right.start();
      await left.start();
      expect(
        await left.sync(LanPeerAddress(remote.id, '127.0.0.1', end.port)),
        2,
      );
      expect((await first.storage.getThread('from-b'))?.content, 'from B');
      expect((await second.storage.getThread('from-a'))?.content, 'from A');
    },
  );

  test('LAN transport rejects nonprivate addresses', () {
    for (final address in ['8.8.8.8', '172.32.0.1', '224.0.0.251', '::1']) {
      expect(isPrivateAddress(InternetAddress(address)), isFalse);
    }
    for (final address in [
      '192.168.3.8',
      '172.31.0.1',
      '10.0.0.4',
      '169.254.2.3',
    ]) {
      expect(isPrivateAddress(InternetAddress(address)), isTrue);
    }
  });

  test('QR frames reassemble in any order and reject mixed transfers', () {
    final input = 'abcd' * 150;
    final frames = ShareQrFrames.split(input);
    final reader = ShareQrFrames();
    expect(reader.accept(frames[1]), isNull);
    expect(reader.accept(frames[1]), isNull);
    expect(
      () => reader.accept(ShareQrFrames.split('different').single),
      throwsFormatException,
    );
    expect(reader.accept(frames[0]), isNull);
    expect(reader.accept(frames[2]), input);
  });

  test('QR code supports the maximum byte payload with a complete matrix', () {
    final grid = LocalQrCode.encode('A' * LocalQrCode.capacity);
    expect(grid.modules.length, 57);
    expect(grid.modules.every((row) => row.length == 57), isTrue);
    expect(grid.modules[3][3], isTrue);
    expect(
      () => LocalQrCode.encode('A' * (LocalQrCode.capacity + 1)),
      throwsFormatException,
    );
  });

  test(
    'passphrase crypto rejects the wrong password and tampered data',
    () async {
      const crypto = CryptoService();
      final encrypted = await crypto.encryptJson({
        'private': 'held thought',
      }, 'a strong passphrase');
      expect(await crypto.decryptJson(encrypted, 'a strong passphrase'), {
        'private': 'held thought',
      });
      await expectLater(
        crypto.decryptJson(encrypted, 'bad password'),
        throwsA(isA<CryptoException>()),
      );
      final changed = jsonDecode(encrypted) as Map<String, dynamic>;
      changed['mac'] = base64Encode(List.filled(16, 0));
      await expectLater(
        crypto.decryptJson(jsonEncode(changed), 'a strong passphrase'),
        throwsA(isA<CryptoException>()),
      );
    },
  );

  test('v1 passphrase share remains importable', () async {
    const crypto = CryptoService();
    final payload = await crypto.encryptJson({
      'type': 'ghost_thread',
      'thread': {
        'content': 'Old thought',
        'createdAt': at.toIso8601String(),
        'contextAtCreation': {'latitude': 37.7749, 'longitude': -122.4194},
      },
    }, 'passphrase');
    final imported = await const ShareService().readPayload(
      payload,
      passphrase: 'passphrase',
    );
    expect(imported.thread.content, 'Old thought');
    expect(imported.thread.contextAtCreation, {'geohash': '9q8yyk'});
  });
}
