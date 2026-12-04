import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/media_path_io.dart'
    if (dart.library.js_interop) '../services/media_path_web.dart'
    as local_media;
import '../services/sync/qr_code.dart';

class LocalQr extends StatelessWidget {
  const LocalQr({required this.data, super.key});
  final String data;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'GhostThread QR code',
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(painter: _QrPainter(LocalQrCode.encode(data))),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.qr);
  final LocalQrCode qr;

  @override
  void paint(Canvas canvas, Size size) {
    const quiet = 4;
    final step = (size.shortestSide / (LocalQrCode.size + quiet * 2))
        .floorToDouble();
    final offset = (size.shortestSide - step * LocalQrCode.size) / 2;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final ink = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var y = 0; y < LocalQrCode.size; y++) {
      for (var x = 0; x < LocalQrCode.size; x++) {
        if (qr.modules[y][x]) {
          canvas.drawRect(
            Rect.fromLTWH(offset + x * step, offset + y * step, step, step),
            ink,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.qr != qr;
}

Future<String?> scanLocalQr() async {
  try {
    final image = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
      requestFullMetadata: false,
      maxWidth: 1500,
      maxHeight: 1500,
    );
    if (image == null) return null;
    try {
      return await const MethodChannel('ghostthread/qr')
          .invokeMethod<String>('scan', await image.readAsBytes());
    } finally {
      try {
        await local_media.discardPickedPhoto(image.path);
      } on Object {
        // A platform picker may release its temporary copy on its own.
      }
    }
  } on Object {
    return null;
  }
}

bool get supportsQrCamera =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);
