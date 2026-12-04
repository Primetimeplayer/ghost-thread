import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/services/private_store.dart';
import 'package:ghost_thread/services/settings_service.dart';
import 'package:ghost_thread/services/storage_service.dart';
import 'package:hive/hive.dart';

void main() {
  test(
    'migrates v1 threads, settings and flags and removes plaintext boxes',
    () async {
      final directory = await Directory.systemTemp.createTemp('ghost-v1-');
      addTearDown(() => directory.delete(recursive: true));
      Hive.init(directory.path);
      final threads = await Hive.openBox<String>('ghost_threads');
      await threads.put(
        'old',
        '{"id":"old","createdAt":"2025-01-02T03:04:05","content":"migration secret text","contextAtCreation":{"latitude":37.7749,"longitude":-122.4194,"locationAccuracyMeters":14,"hour":3}}',
      );
      final settings = await Hive.openBox<String>('ghost_settings');
      await settings.put(
        'settings',
        '{"useLocation":true,"matchSensitivity":0.65}',
      );
      final meta = await Hive.openBox<dynamic>('ghost_meta');
      await meta.put('embedding_backfill_v1', true);
      await Hive.close();

      final key = List<int>.generate(32, (index) => index);
      final store = await PrivateStore.open(
        testDirectory: directory.path,
        testKey: key,
      );
      final storage = StorageService(store);
      final migrated = (await storage.getThread('old'))!;
      expect(migrated.content, 'migration secret text');
      expect(migrated.contextAtCreation, {'geohash': '9q8yyk', 'hour': 3});
      final restored = (await SettingsService.init(store)).load();
      expect(restored.matchSensitivity, 0.65);
      expect(restored.hidePreviews, isTrue);
      expect(
        await storage.metadata((box) async => box.get('embedding_backfill_v1')),
        isTrue,
      );
      for (final name in ['ghost_threads', 'ghost_settings', 'ghost_meta']) {
        expect(await Hive.boxExists(name), isFalse);
      }
      final encoded = await File('${directory.path}/ghost_threads_v2.hive')
          .readAsBytes();
      expect(
        String.fromCharCodes(encoded),
        isNot(contains('migration secret text')),
      );

      final reopened = await PrivateStore.open(
        testDirectory: directory.path,
        testKey: key,
      );
      expect(
        (await StorageService(reopened).getThread('old'))?.content,
        migrated.content,
      );
    },
  );

  test(
    'two isolates increment the same encrypted value without a lost write',
    () async {
      final directory = await Directory.systemTemp.createTemp('ghost-lock-');
      addTearDown(() => directory.delete(recursive: true));
      final path = directory.path;
      await Future.wait([
        Isolate.run(() => increment(path)),
        Isolate.run(() => increment(path)),
      ]);
      final store = await PrivateStore.open(
        testDirectory: path,
        testKey: List.filled(32, 1),
      );
      expect(
        await StorageService(store).metadata((box) async => box.get('count')),
        10,
      );
    },
  );
}

Future<void> increment(String path) async {
  final store = await PrivateStore.open(
    testDirectory: path,
    testKey: List.filled(32, 1),
  );
  final storage = StorageService(store);
  for (var index = 0; index < 5; index++) {
    await storage.metadata((box) async {
      final current = box.get('count', defaultValue: 0) as int;
      await Future<void>.delayed(const Duration(milliseconds: 4));
      await box.put('count', current + 1);
    });
  }
}
