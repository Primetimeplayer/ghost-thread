import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _files = MethodChannel('ghostthread/files');

bool get useDesktopFiles => switch (defaultTargetPlatform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  _ => false,
};

Future<Uint8List?> openLocalFile(List<String> extensions, int limit) async {
  if (useDesktopFiles) {
    final file = await FileSelectorPlatform.instance.openFile(
      acceptedTypeGroups: [
        XTypeGroup(label: 'GhostThread files', extensions: extensions),
      ],
    );
    if (file == null) return null;
    if (await file.length() > limit) {
      throw const FormatException('The file is too large.');
    }
    return file.readAsBytes();
  }
  return _files.invokeMethod<Uint8List>('open', limit);
}

Future<bool> saveDesktopFile(String name, String mime, Uint8List bytes) async {
  if (!useDesktopFiles) return false;
  final target = await FileSelectorPlatform.instance.getSaveLocation(
    options: SaveDialogOptions(suggestedName: name),
  );
  if (target != null) {
    await XFile.fromData(bytes, name: name, mimeType: mime).saveTo(target.path);
  }
  return true;
}
