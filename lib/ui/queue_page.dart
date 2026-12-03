import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import 'song_picker_page.dart';
import 'song_tile.dart' show withAudio, showMessage;
import '../data/database.dart';

/// The current play queue. Tap to jump, drag the handle to reorder, X to
/// remove, the top button clears it.
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('مسح القائمة؟'),
        content: const Text('هيقف التشغيل وتتفضى قائمة الانتظار.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('امسح')),
        ],
      ),
    );
    if (ok == true) await audioHandler.clearQueue();
  }

  Future<void> _add(BuildContext context) async {
    final song = await Navigator.of(context).push<Song>(
      MaterialPageRoute<Song>(builder: (_) => const SongPickerPage()),
    );
    if (song == null || !context.mounted) return;
    await withAudio(context, () => audioHandler.addToQueue(song));
    showMessage(context, 'اتضافت لآخر القائمة');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('قائمة الانتظار'),
        actions: [
          IconButton(
            tooltip: 'إضافة أغنية',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _add(context),
          ),
          IconButton(
            tooltip: 'مسح القائمة',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () => _clear(context),
          ),
        ],
      ),
      body: StreamBuilder<List<MediaItem>>(
        stream: audioHandler.queue,
        builder: (context, queueSnap) {
          final items = queueSnap.data ?? const <MediaItem>[];
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'القائمة فاضية. شغّل أغنية أو اضغط + عشان تضيف.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return StreamBuilder<PlaybackState>(
            stream: audioHandler.playbackState,
            builder: (context, stateSnap) {
              final current = stateSnap.data?.queueIndex;
              return ReorderableListView.builder(
                itemCount: items.length,
                onReorder: (oldIndex, newIndex) {
                  if (newIndex > oldIndex) newIndex -= 1;
                  audioHandler.moveInQueue(oldIndex, newIndex);
                },
                itemBuilder: (context, i) {
                  final it = items[i];
                  final active = i == current;
                  return ListTile(
                    key: ValueKey('q$i-${it.id}'),
                    selected: active,
                    leading: Icon(
                      active ? Icons.equalizer_rounded : Icons.music_note_outlined,
                    ),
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
