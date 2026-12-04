import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'package:flutter/material.dart';

import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../main.dart';
import 'widgets.dart';
import 'song_picker_page.dart';
import 'song_tile.dart' show withAudio, showMessage;
import '../data/database.dart';

/// The current play queue. Tap to jump, drag the handle to reorder, X to
/// remove, the top button clears it. Long press picks rows, the way every
/// other list in the app does.
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('مسح القائمة؟')),
        content: Text(tr('هيقف التشغيل وتتفضى قائمة الانتظار.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('لا'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('امسح'))),
        ],
      ),
    );
    if (ok == true) await audioHandler.clearQueue();
  }

  Future<void> _add(BuildContext context) async {
    final song = await Navigator.of(context).push<Song>(
      MaterialPageRoute<Song>(builder: (_) => SongPickerPage()),
    );
    if (song == null || !context.mounted) return;
    await withAudio(context, () => audioHandler.addToQueue(song));
    showMessage(context, tr('اتضافت لآخر القائمة'));
  }

  AppBar _bar(BuildContext context) {
    if (selection.active) {
      return selectionAppBar(context, actions: [
        selectionSelectAll(context),
        IconButton(
          tooltip: tr('إزالة من قائمة الانتظار'),
          icon: const Icon(Icons.delete_outline_rounded),
          onPressed: () => removeSelectionFromQueue(context),
        ),
      ]);
    }
    return AppBar(
      title: Text(tr('قائمة الانتظار')),
      actions: [
        IconButton(
          tooltip: tr('إضافة أغنية'),
          icon: Icon(Icons.add_rounded),
          onPressed: () => _add(context),
        ),
        IconButton(
          tooltip: tr('مسح القائمة'),
          icon: Icon(Icons.delete_sweep_outlined),
          onPressed: () => _clear(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: selectionTick,
      builder: (context, _, __) => Scaffold(
        appBar: _bar(context),
        body: StreamBuilder<List<MediaItem>>(
          stream: audioHandler.queue,
          builder: (context, queueSnap) {
            final items = queueSnap.data ?? <MediaItem>[];
            if (items.isEmpty) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    tr('القائمة فاضية. شغّل أغنية أو اضغط + عشان تضيف.'),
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
                final picking = selection.active;
                return Column(
                  children: [
                    ValueListenableBuilder<String>(
                      valueListenable: AppSettings.queueSort,
                      builder: (context, sortKey, _) => SortRow(
                        label: tr(queueSortOptions[sortKey] ?? ''),
                        countText: '${(current ?? 0) + 1}/${items.length}',
                        options: queueSortOptions,
                        current: sortKey,
                        onPick: (k) {
                          if (k == 'custom') return;
                          AppSettings.setQueueSort(k);
                          audioHandler.sortQueue(k);
                        },
                      ),
                    ),
                    Expanded(
                      child: SelectableScopeRegistrar(
                        scope: SelectableScope(
                          slots: [for (var i = 0; i < items.length; i++) i],
                        ),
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
                            final picked = selection.hasSlot(i);
                            final sid = it.extras?['songId'];
                            return ListTile(
                              key: ValueKey('q$i-${it.id}'),
                              contentPadding:
                                  EdgeInsetsDirectional.only(start: Gap.page, end: 0),
                              leading: picking
                                  ? SizedBox(
                                      width: Gap.tile,
                                      height: Gap.tile,
                                      child: Icon(
                                        picked
                                            ? Icons.check_circle_rounded
                                            : Icons.radio_button_unchecked,
                                        size: 26,
                                        color: picked ? scheme.primary : scheme.outline,
                                      ),
                                    )
                                  : ArtTile(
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
                                          : Icon(
                                              Icons.music_note_rounded,
                                              color: scheme.onSurface,
                                            ),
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
                                it.artist ?? tr('فنان غير معروف'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: active ? TextStyle(color: scheme.primary) : null,
                              ),
                              selected: picked,
                              selectedTileColor: scheme.primary.withValues(alpha: 0.08),
                              onLongPress: () {
                                selection.toggleSlot(i);
                                selectionChanged();
                              },
                              onTap: () {
                                if (picking) {
                                  selection.toggleSlot(i);
                                  selectionChanged();
                                  return;
                                }
                                audioHandler.skipToQueueItem(i);
                              },
                              trailing: picking
                                  ? null
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ReorderableDragStartListener(
                                          index: i,
                                          child: Padding(
                                            padding: EdgeInsets.all(8),
                                            child: Icon(Icons.drag_handle_rounded),
                                          ),
                                        ),
                                        PopupMenuButton<String>(
                                          onSelected: (_) => audioHandler.removeFromQueue(i),
                                          itemBuilder: (_) => [
                                            PopupMenuItem(
                                              value: 'remove',
                                              child: Text(tr('إزالة من القائمة')),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
