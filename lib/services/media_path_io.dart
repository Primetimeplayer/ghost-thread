import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String> recordingPath(String id) async =>
    '${(await getTemporaryDirectory()).path}/ghost_voice_$id.m4a';

Future<void> discardRecording(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}

Future<void> discardPickedPhoto(String path) async {
  final cache = await getTemporaryDirectory();
  final canonical = await File(path).resolveSymbolicLinks();
  final root = await cache.resolveSymbolicLinks();
  if (canonical.startsWith('$root${Platform.pathSeparator}')) {
    await discardRecording(canonical);
  }
}
