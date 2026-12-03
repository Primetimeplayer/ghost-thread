import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

Future<Uint8List?> openLocalFile(List<String> extensions, int limit) {
  final picker = HTMLInputElement()
    ..type = 'file'
    ..accept = extensions.map((extension) => '.$extension').join(',');
  final result = Completer<Uint8List?>();
  picker.addEventListener(
    'cancel',
    ((Event _) {
      if (!result.isCompleted) result.complete();
    }).toJS,
  );
  picker.addEventListener(
    'change',
    ((Event _) {
      Future<void> read() async {
        final file = picker.files?.item(0);
        if (file == null) {
          result.complete();
        } else if (file.size > limit) {
          result.completeError(const FormatException('The file is too large.'));
        } else {
          try {
            result.complete(
              (await file.arrayBuffer().toDart).toDart.asUint8List(),
            );
          } on Object catch (error, stack) {
            result.completeError(error, stack);
          }
        }
      }

      unawaited(read());
    }).toJS,
  );
  picker.click();
  return result.future;
}

Future<bool> saveDesktopFile(String name, String mime, Uint8List bytes) async =>
    false;
