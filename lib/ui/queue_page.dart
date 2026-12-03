import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../main.dart';

/// The current play queue. Tap to jump, X to remove.
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('قائمة الانتظار')),
      body: StreamBuilder<List<MediaItem>>(
        stream: audioHandler.queue,
        builder: (context, queueSnap) {
          final items = queueSnap.data ?? const <MediaItem>[];
          if (items.isEmpty) return const Center(child: Text('القائمة فاضية'));
          return StreamBuilder<PlaybackState>(
            stream: audioHandler.playbackState,
            builder: (context, stateSnap) {
              final current = stateSnap.data?.queueIndex;
              return ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final it = items[i];
                  final active = i == current;
                  return ListTile(
                    selected: active,
                    leading: Icon(active ? Icons.equalizer_rounded : Icons.music_note_rounded),
                    title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(it.artist ?? 'فنان غير معروف', maxLines: 1),
                    onTap: () => audioHandler.skipToQueueItem(i),
                    trailing: IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => audioHandler.removeFromQueue(i),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
