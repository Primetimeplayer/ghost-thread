import 'package:hive/hive.dart';

import '../models/ghost_thread.dart';
import 'private_store_io.dart'
    if (dart.library.js_interop) 'private_store_web.dart'
    as platform;

/// Opens encrypted boxes only inside a short transaction. Background engines
/// and browser tabs use the same lock as the UI before opening Hive.
class PrivateStore {
  PrivateStore._(this.directory);

  static const threads = 'ghost_threads_v2';
  static const settings = 'ghost_settings_v2';
  static const meta = 'ghost_meta_v2';
  static const learning = 'ghost_learning_v2';
  static const attachments = 'ghost_attachments_v2';
  static const sync = 'ghost_sync_v2';
  static const _legacy = <String, String>{
    threads: 'ghost_threads',
    settings: 'ghost_settings',
    meta: 'ghost_meta',
  };
  static const _migrated = 'plaintext_migrated_v2';

  static Future<void> _tail = Future<void>.value();

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final work = _tail.then((_) => action());
    _tail = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  final String? directory;
  late final HiveAesCipher _cipher;

  static Future<PrivateStore> open({
    String? testDirectory,
    List<int>? testKey,
    bool background = false,
  }) async {
    final directory =
        testDirectory ??
        await platform.privateDirectory(background: background);
    final store = PrivateStore._(directory);
    await _serialize(
      () => platform.withStoreLock(directory, () async {
        Hive.init(directory);
        final exists =
            await platform.boxExists(threads) ||
            await platform.boxExists(settings) ||
            await platform.boxExists(meta) ||
            await platform.boxExists(learning) ||
            await platform.boxExists(attachments) ||
            await platform.boxExists(sync);
        store._cipher = HiveAesCipher(
          testKey ?? await platform.hiveKey(exists: exists),
        );
        await store._migrate();
      }),
    );
    return store;
  }

  Future<T> transaction<T>(Future<T> Function(PrivateStore) action) =>
      _serialize(
        () => platform.withStoreLock(directory, () async {
          Hive.init(directory);
          try {
            return await action(this);
          } finally {
            await Hive.close();
          }
        }),
      );

  Future<Box<E>> box<E>(String name) =>
      Hive.openBox<E>(name, encryptionCipher: _cipher, crashRecovery: false);

  Future<void> _migrate() async {
    try {
      final flags = await box<dynamic>(meta);
      final migrated = flags.get(_migrated) == true;
      await flags.close();
      if (!migrated) {
        await _copy<String>(
          threads,
          (raw) => GhostThread.fromJson(raw).toJson(),
        );
        await _copy<String>(settings, (raw) => raw);
        await _copy<dynamic>(meta, (raw) => raw);
        final marker = await box<dynamic>(meta);
        await marker.put(_migrated, true);
        await marker.flush();
      }
    } finally {
      await Hive.close();
    }
    // A restart after the commit marker can finish cleanup without overwriting
    // any newer writes. Legacy boxes are kept if copying or flushing fails.
    for (final name in _legacy.values) {
      if (await platform.boxExists(name)) await Hive.deleteBoxFromDisk(name);
    }
  }

  Future<void> _copy<E>(String name, E Function(E) upgrade) async {
    final from = _legacy[name]!;
    if (!await platform.boxExists(from, requireIdle: true)) return;
    final source = await Hive.openBox<E>(from, crashRecovery: false);
    final destination = await box<E>(name);
    final values = <dynamic, E>{
      for (final entry in source.toMap().entries)
        entry.key: upgrade(entry.value),
    };
    await destination.putAll(values);
    await destination.flush();
    await source.close();
    await destination.close();
    final verified = await box<E>(name);
    for (final entry in values.entries) {
      if (verified.get(entry.key) != entry.value) {
        throw StateError('The encrypted copy of $from could not be verified.');
      }
    }
    await verified.close();
  }
}
