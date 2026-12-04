import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import 'automation_service.dart';
import 'context_service.dart';
import 'embedding_service.dart';
import 'home_widget_service.dart';
import 'notification_service.dart';
import 'private_store.dart';
import 'settings_service.dart';
import 'storage_service.dart';

Future<void> receiveFromWatch() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const channel = MethodChannel('ghostthread/watch_inbox');
  try {
    final message = await channel.invokeMapMethod<String, Object?>('delivery');
    final id = message?['id'];
    final text = message?['text'];
    final bytes = message?['audio'];
    if (id is! String || !SurfaceAction.validId(id)) return;
    final content = text is String
        ? CaptureInput.fromText(text)?.text ?? ''
        : '';
    final voice =
        bytes is Uint8List && bytes.isNotEmpty && bytes.length < 5_000_000;
    if (content.isEmpty && !voice) return;

    final store = await PrivateStore.open(background: true);
    final settings = (await SettingsService.init(store)).load();
    if (!settings.watchCapture) return;
    final storage = StorageService(store);
    if (await storage.getThread(id) != null) return;
    final signals = await ContextService(storage: storage)
        .captureContext(settings: settings);
    final attachment = ThreadAttachment(
      id: '${id}_voice',
      kind: AttachmentKind.voice,
      mimeType: 'audio/mp4',
    );
    const embeddings = EmbeddingService();
    await storage.saveCapture(
      GhostThread(
        id: id,
        content: content,
        createdAt: DateTime.now(),
        embedding: embeddings.embed(content),
        embeddingVersion: embeddings.version,
        contextAtCreation: signals,
        attachments: [if (voice) attachment],
        transcriptState: voice ? TranscriptState.pending : null,
      ),
      [if (voice) AttachmentData(attachment, bytes)],
    );

    await const HomeWidgetService().refresh(
      activeThreads: await storage.getActiveThreads(),
      hidePreview: settings.hidePreviews,
    );
    if (voice) {
      final transcript = settings.offlineTranscript
          ? (await channel.invokeMethod<String>('offlineTranscript'))?.trim() ??
                ''
          : '';
      await storage.mutateThread(
        id,
        (thread) => thread.copyWith(
          transcript: transcript,
          embedding: embeddings.embed('$content $transcript'),
          transcriptState: transcript.isEmpty
              ? TranscriptState.unavailable
              : TranscriptState.available,
        ),
      );
    }
  } on Object {
    debugPrint('A paired watch delivery could not finish.');
  } finally {
    await channel.invokeMethod<void>('finished');
  }
}
