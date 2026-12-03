import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../models/ghost_thread.dart';
import '../models/thread_attachment.dart';
import '../providers/service_providers.dart';
import '../providers/settings_provider.dart';
import '../providers/thread_providers.dart';
import '../services/capture_media_service.dart';
import '../services/embedding_service.dart';
import '../services/storage_service.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({
    super.key,
    this.startVoice = false,
    this.initialText = '',
    this.initialTags = const [],
  });

  final bool startVoice;
  final String initialText;
  final List<String> initialTags;

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  late final _controller = TextEditingController(text: widget.initialText);
  late final _media = CaptureMediaService();
  AttachmentData? _photo;
  bool _isSaving = false;
  bool _recording = false;
  bool _openingMedia = false;
  Timer? _recordingLimit;

  @override
  void initState() {
    super.initState();
    if (widget.startVoice) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(settingsProvider).voiceCapture) {
          _startRecording();
        }
      });
    }
  }

  @override
  void dispose() {
    _recordingLimit?.cancel();
    _controller.dispose();
    unawaited(_media.dispose());
    super.dispose();
  }

  void _report(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _startRecording() async {
    if (_openingMedia || _recording || _isSaving) return;
    setState(() => _openingMedia = true);
    try {
      if (!await _media.hasMicrophone()) {
        if (!mounted) return;
        final approved = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Allow microphone access?'),
            content: const Text('Your recording is saved on this device.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Allow'),
              ),
            ],
          ),
        );
        if (approved != true || !await _media.hasMicrophone(request: true)) {
          return;
        }
      }
      if (!mounted) return;
      await _media.startVoice();
      if (!mounted) return;
      setState(() => _recording = true);
      _recordingLimit = Timer(const Duration(seconds: 90), _stopRecording);
    } on Object {
      _report('The microphone is unavailable.');
    } finally {
      if (mounted) setState(() => _openingMedia = false);
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _openingMedia) return;
    _recordingLimit?.cancel();
    final settings = ref.read(settingsProvider);
    setState(() => _openingMedia = true);
    try {
      final voice = await _media.stopVoice(
        transcript: settings.offlineTranscript,
      );
      if (!mounted) {
        await voice?.finishTranscript();
        return;
      }
      setState(() => _recording = false);
      if (voice == null) {
        _report('No voice audio was recorded.');
      } else {
        await _save(voice: voice);
      }
    } on Object {
      _report('Could not save this recording.');
    } finally {
      if (mounted) setState(() => _openingMedia = false);
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_openingMedia || _isSaving || _recording) return;
    setState(() => _openingMedia = true);
    try {
      final photo = await _media.pickPhoto(source);
      if (mounted && photo != null) setState(() => _photo = photo);
    } on Object {
      _report('Could not attach the selected photo.');
    } finally {
      if (mounted) setState(() => _openingMedia = false);
    }
  }

  Future<void> _save({VoiceCapture? voice}) async {
    if (_isSaving || _recording) return;
    final content = _controller.text.trim();
    final attachments = [?_photo, ?voice?.data];
    if (content.isEmpty && attachments.isEmpty) return;
    setState(() => _isSaving = true);
    final settings = ref.read(settingsProvider);
    final storage = ref.read(storageServiceProvider);
    final widgets = ref.read(homeWidgetServiceProvider);
    final embeddings = ref.read(embeddingServiceProvider);
    final id = const Uuid().v4();
    try {
      final signals = await ref
          .read(contextServiceProvider)
          .captureContext(settings: settings);
      final thread = GhostThread(
        id: id,
        content: content,
        createdAt: DateTime.now(),
        contextAtCreation: signals,
        tags: widget.initialTags,
        embedding: embeddings.embed(content),
        embeddingVersion: embeddings.version,
        attachments: attachments.map((data) => data.attachment).toList(),
        transcriptState: voice == null ? null : TranscriptState.pending,
      );
      await storage.saveCapture(thread, attachments);
      if (voice != null) {
        unawaited(_finishVoice(voice, storage, embeddings, id));
      }
      unawaited(
        storage.getActiveThreads().then(
          (items) => widgets.refresh(
            activeThreads: items,
            hidePreview: settings.hidePreviews,
          ),
        ),
      );
      if (!mounted) return;
      ref.invalidate(activeThreadsProvider);
      _report('Thread saved');
      Navigator.of(context).pop();
    } on Object {
      if (voice != null) unawaited(voice.finishTranscript());
      if (mounted) setState(() => _isSaving = false);
      _report('Could not save the thought. Try again.');
    }
  }

  Future<void> _finishVoice(
    VoiceCapture voice,
    StorageService storage,
    EmbeddingProvider embeddings,
    String id,
  ) async {
    try {
      final transcript = await voice.finishTranscript();
      await storage.mutateThread(
        id,
        (thread) => thread.copyWith(
          transcript: transcript,
          transcriptState: transcript == null
              ? TranscriptState.unavailable
              : TranscriptState.available,
          embedding: transcript == null
              ? thread.embedding
              : embeddings.embed('${thread.searchableText} $transcript'),
        ),
      );
    } on Object {
      debugPrint('Could not update the offline transcript.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final mediaEnabled = !_isSaving && !_openingMedia;
    return Scaffold(
      appBar: AppBar(title: const Text('Capture')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: !widget.startVoice,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  keyboardType: TextInputType.multiline,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'What’s on your mind?',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              if (widget.initialTags.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final tag in widget.initialTags)
                      Chip(label: Text(tag)),
                  ],
                ),
              if (_photo case final photo?)
                ListTile(
                  leading: Image.memory(
                    photo.bytes,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    cacheWidth: 120,
                  ),
                  title: const Text('Photo attached'),
                  trailing: IconButton(
                    tooltip: 'Remove photo',
                    icon: const Icon(Icons.close),
                    onPressed: mediaEnabled
                        ? () => setState(() => _photo = null)
                        : null,
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (settings.voiceCapture)
                    TextButton.icon(
                      onPressed: mediaEnabled
                          ? (_recording ? _stopRecording : _startRecording)
                          : null,
                      icon: Icon(
                        _recording
                            ? Icons.stop_circle_outlined
                            : Icons.mic_none,
                      ),
                      label: Text(
                        _recording ? 'Stop and save' : 'Record voice',
                      ),
                    ),
                  if (settings.photoCapture) ...[
                    if (!kIsWeb &&
                        (defaultTargetPlatform == TargetPlatform.android ||
                            defaultTargetPlatform == TargetPlatform.iOS))
                      TextButton.icon(
                        onPressed: mediaEnabled && !_recording
                            ? () => _pickPhoto(ImageSource.camera)
                            : null,
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Camera'),
                      ),
                    TextButton.icon(
                      onPressed: mediaEnabled && !_recording
                          ? () => _pickPhoto(ImageSource.gallery)
                          : null,
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Choose photo'),
                    ),
                  ],
                ],
              ),
              FilledButton.icon(
                onPressed:
                    mediaEnabled &&
                        !_recording &&
                        (_controller.text.trim().isNotEmpty || _photo != null)
                    ? () => _save()
                    : null,
                icon: const Icon(Icons.check),
                label: Text(_isSaving ? 'Saving…' : 'Save thought'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
