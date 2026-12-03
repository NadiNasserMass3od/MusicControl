import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../main.dart';
import 'widgets.dart';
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
              final scheme = Theme.of(context).colorScheme;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(Gap.page, 8, Gap.page, 4),
                    child: SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          Icon(Icons.sort_rounded, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Text(
                            'ترتيب مخصص',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${(current ?? 0) + 1}/${items.length}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: items.length,
                      onReorder: (oldIndex, newIndex) {
                        if (newIndex > oldIndex) newIndex -= 1;
                        audioHandler.moveInQueue(oldIndex, newIndex);
                      },
                      itemBuilder: (context, i) {
                        final it = items[i];
                        final active = i == current;
                        final sid = it.extras?['songId'];
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey('q$i-${it.id}'),
                          index: i,
                          child: ListTile(
                            contentPadding:
                                const EdgeInsetsDirectional.only(start: Gap.page, end: 0),
                            leading: ArtTile(
                              child: sid is int
                                  ? QueryArtworkWidget(
                                      id: sid,
                                      type: ArtworkType.AUDIO,
                                      size: 200,
                                      artworkWidth: Gap.tile,
                                      artworkHeight: Gap.tile,
                                      artworkBorder: BorderRadius.circular(18),
                                      nullArtworkWidget: Icon(
                                        Icons.music_note_rounded,
                                        color: scheme.onSurface,
                                      ),
                                    )
                                  : Icon(Icons.music_note_rounded, color: scheme.onSurface),
                            ),
                            title: Text(
                              it.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: active ? scheme.primary : null,
                              ),
                            ),
                            subtitle: Text(
                              it.artist ?? 'فنان غير معروف',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: active ? TextStyle(color: scheme.primary) : null,
                            ),
                            onTap: () => audioHandler.skipToQueueItem(i),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(Icons.drag_handle_rounded),
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  onSelected: (_) => audioHandler.removeFromQueue(i),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
