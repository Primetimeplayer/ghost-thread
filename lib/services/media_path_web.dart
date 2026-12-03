import 'dart:js_interop';

@JS('URL.revokeObjectURL')
external void _revoke(JSString path);

Future<String> recordingPath(String id) async => id;

Future<void> discardRecording(String path) async {
  if (path.startsWith('blob:')) _revoke(path.toJS);
}

Future<void> discardPickedPhoto(String path) => discardRecording(path);
