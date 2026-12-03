import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/thread_attachment.dart';
import '../providers/thread_providers.dart';

class ThoughtPhoto extends ConsumerWidget {
  const ThoughtPhoto({
    required this.attachment,
    this.thumbnail = false,
    super.key,
  });
  final ThreadAttachment attachment;
  final bool thumbnail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(attachmentProvider(attachment.id)).value;
    if (data == null) return const Icon(Icons.image_outlined);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.memory(
        data,
        width: thumbnail ? 52 : null,
        height: thumbnail ? 52 : null,
        cacheWidth: thumbnail ? 160 : null,
        fit: thumbnail ? BoxFit.cover : BoxFit.contain,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
      ),
    );
  }
}

class ThoughtAudio extends ConsumerStatefulWidget {
  const ThoughtAudio({required this.attachment, super.key});
  final ThreadAttachment attachment;

  @override
  ConsumerState<ThoughtAudio> createState() => _ThoughtAudioState();
}

class _ThoughtAudioState extends ConsumerState<ThoughtAudio> {
  final _player = AudioPlayer();
  StreamSubscription<PlayerState>? _states;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _states = _player.onPlayerStateChanged.listen((state) {
      if (mounted) setState(() => _playing = state == PlayerState.playing);
    });
  }

  @override
  void dispose() {
    unawaited(_states?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(attachmentProvider(widget.attachment.id)).value;
    return OutlinedButton.icon(
      onPressed: data == null
          ? null
          : () async {
              try {
                if (_playing) {
                  await _player.stop();
                } else {
                  await _player.play(
                    BytesSource(data, mimeType: widget.attachment.mimeType),
                  );
                }
              } on Object {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Could not play this recording.'),
                    ),
                  );
                }
              }
            },
      icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
      label: Text(_playing ? 'Stop recording playback' : 'Play recording'),
    );
  }
}
