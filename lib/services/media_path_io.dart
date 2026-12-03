import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String> recordingPath(String id) async =>
    '${(await getTemporaryDirectory()).path}/ghost_voice_$id.m4a';

Future<void> discardRecording(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}
