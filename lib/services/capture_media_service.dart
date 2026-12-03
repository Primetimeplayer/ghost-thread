import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import '../models/thread_attachment.dart';
import 'media_path_io.dart'
    if (dart.library.js_interop) 'media_path_web.dart'
    as platform;

class VoiceCapture {
  const VoiceCapture(this.data, this.finishTranscript);
  final AttachmentData data;
  final Future<String?> Function() finishTranscript;
}

/// The web implementation uses MediaRecorder through record. Speech
/// recognition is available only through the explicit native offline channel.
class CaptureMediaService {
  final _recorder = AudioRecorder();
  final _picker = ImagePicker();
  static const _speech = MethodChannel('ghostthread/offline_speech');

  Future<bool> hasMicrophone({bool request = false}) =>
      _recorder.hasPermission(request: request);

  Future<void> startVoice() async {
    final path = await platform.recordingPath(const Uuid().v4());
    await _recorder.start(
      RecordConfig(
        encoder: kIsWeb ? AudioEncoder.wav : AudioEncoder.aacLc,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 32000,
      ),
      path: path,
    );
  }

  Future<VoiceCapture?> stopVoice({required bool transcript}) async {
    final path = await _recorder.stop();
    if (path == null) return null;
    final bytes = await XFile(path).readAsBytes();
    if (bytes.isEmpty || bytes.length > AttachmentKind.maxBytes) {
      await platform.discardRecording(path);
      return null;
    }
    final supported =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return VoiceCapture(
      AttachmentData(
        ThreadAttachment(
          id: const Uuid().v4(),
          kind: AttachmentKind.voice,
          mimeType: kIsWeb ? 'audio/wav' : 'audio/mp4',
        ),
        bytes,
      ),
      () async {
        try {
          if (!transcript || !supported) return null;
          final value = await _speech
              .invokeMethod<String>('transcribe', path)
              .timeout(const Duration(seconds: 18));
          return value?.trim().isNotEmpty == true ? value!.trim() : null;
        } on Object {
          return null;
        } finally {
          await platform.discardRecording(path);
        }
      },
    );
  }

  Future<AttachmentData?> pickPhoto(ImageSource source) async {
    final selected = await _picker.pickImage(
      source: source,
      requestFullMetadata: false,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
    );
    if (selected == null) return null;
    try {
      if (await selected.length() > AttachmentKind.maxBytes) {
        throw const FormatException('The photo is too large.');
      }
      final bytes = await compute(sanitizePhoto, await selected.readAsBytes());
      return AttachmentData(
        ThreadAttachment(
          id: const Uuid().v4(),
          kind: AttachmentKind.photo,
          mimeType: 'image/jpeg',
        ),
        bytes,
      );
    } finally {
      try {
        await platform.discardPickedPhoto(selected.path);
      } on Object {
        // A platform picker may release its temporary copy on its own.
      }
    }
  }

  Future<void> dispose() => _recorder.dispose();

  static Uint8List sanitizePhoto(Uint8List bytes) {
    final decoded = image.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Unsupported photo.');
    final oriented = image.bakeOrientation(decoded);
    final width = oriented.width;
    final height = oriented.height;
    final limit = width > height ? width : height;
    final resized = limit <= 1600
        ? oriented
        : image.copyResize(
            oriented,
            width: (width * 1600 / limit).round().clamp(1, 1600),
            height: (height * 1600 / limit).round().clamp(1, 1600),
          );
    // Reconstruct from pixels so EXIF, XMP, PNG text and ICC fields are absent.
    final clean = image.Image.fromBytes(
      width: resized.width,
      height: resized.height,
      bytes: resized.getBytes(order: image.ChannelOrder.rgb).buffer,
      order: image.ChannelOrder.rgb,
    );
    return image.encodeJpg(clean, quality: 81);
  }
}
