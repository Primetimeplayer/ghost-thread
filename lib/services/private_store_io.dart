import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

const _keyName = 'ghostthread-hive-key-v2';
const _storage = FlutterSecureStorage(
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
  mOptions: MacOsOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);
const _privacy = MethodChannel('ghostthread/privacy');

Future<bool> boxExists(String name, {bool requireIdle = false}) =>
    Hive.boxExists(name);

Future<String?> privateDirectory({required bool background}) async {
  final directory = await getApplicationDocumentsDirectory();
  if (Platform.isIOS && !background) {
    await _privacy.invokeMethod<void>('excludePrivateData', directory.path);
  }
  return directory.path;
}

Future<List<int>> hiveKey({required bool exists}) async {
  final stored = await _storage.read(key: _keyName);
  if (stored != null) return base64Url.decode(stored);
  if (exists) throw StateError('The key for the encrypted store is missing.');
  final random = Random.secure();
  final key = List<int>.generate(32, (_) => random.nextInt(256));
  await _storage.write(key: _keyName, value: base64UrlEncode(key));
  return key;
}

Future<T> withStoreLock<T>(
  String? directory,
  Future<T> Function() action,
) async {
  final file = File('$directory/ghostthread.db-lock');
  if (Platform.isWindows) {
    final lock = await file.open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive, 0, 1);
      return await action();
    } finally {
      await lock.close();
    }
  }

  // POSIX flock locks open file descriptions, including across Flutter engines
  // in the same process. Hive's fcntl lock alone cannot serialize those engines.
  await file.create();
  final native = ffi.DynamicLibrary.process();
  final open = native
      .lookupFunction<
        ffi.Int Function(ffi.Pointer<Utf8>, ffi.Int),
        int Function(ffi.Pointer<Utf8>, int)
      >('open');
  final flock = native
      .lookupFunction<
        ffi.Int Function(ffi.Int, ffi.Int),
        int Function(int, int)
      >('flock');
  final close = native
      .lookupFunction<ffi.Int Function(ffi.Int), int Function(int)>('close');
  final path = file.path.toNativeUtf8();
  final descriptor = open(path, 0);
  malloc.free(path);
  if (descriptor < 0) {
    throw StateError('Could not open the private store lock.');
  }
  try {
    final wait = Stopwatch()..start();
    // LOCK_EX | LOCK_NB. Polling keeps the Flutter isolate responsive.
    while (flock(descriptor, 2 | 4) != 0) {
      if (wait.elapsed >= const Duration(seconds: 20)) {
        throw StateError('The private store is busy.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return await action();
  } finally {
    close(descriptor);
  }
}
