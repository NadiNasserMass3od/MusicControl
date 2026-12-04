import 'package:flutter/material.dart';
import '../core/i18n.dart';
import 'design.dart';

import '../data/database.dart';
import '../data/queries.dart';
import '../audio/audio_handler.dart' show playingNow;
import '../main.dart';
import 'playlist_sheet.dart';
import 'song_tile.dart';
import 'songs_tab.dart';
import 'widgets.dart';

class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DrillHost(builder: _build);
  }

  Widget _build(BuildContext context, OpenDrill open) {
    return StreamBuilder<List<PlaylistInfo>>(
      stream: db.watchPlaylists(),
      builder: (context, snap) {
        final lists = snap.data ?? <PlaylistInfo>[];
        return ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(start: Gap.page, end: 12),
                  leading: const ArtTile(child: Icon(Icons.add_rounded)),
                  title: Text(tr('قائمة تشغيل جديدة')),
                  onTap: () async {
                    final name = await askPlaylistName(context);
                    if (name != null) await db.createPlaylist(name);
                  },
                ),
              ],
            ),
            if (lists.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: EmptyState(
                  icon: Icons.queue_music_rounded,
                  text: 'مفيش قوائم لسه. اعمل قائمة وضيف فيها أغاني.',
                ),
              )
            else
              ValueListenableBuilder(
                valueListenable: playingNow,
                builder: (context, now, _) => StreamBuilder<Set<int>>(
                  stream: db.watchPlaylistsWithSong(now?.id),
                  builder: (context, insideSnap) {
                    final inside = insideSnap.data ?? const <int>{};
                    return Column(
                children: [
                  for (final p in lists)
              ListTile(
                tileColor: inside.contains(p.id)
                    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.10)
                    : null,
                contentPadding: const EdgeInsetsDirectional.only(start: Gap.page, end: 12),
                leading: ArtTile(
                  child: Icon(
                    Icons.queue_music_rounded,
                    color: inside.contains(p.id)
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                title: Text(
                  p.name,
                  style: inside.contains(p.id)
                      ? TextStyle(color: Theme.of(context).colorScheme.primary)
                      : null,
                ),
                subtitle: Text(tr('${p.count} أغنية')),
                onTap: () => open(
                  p.name,
                  StreamBuilder<List<Song>>(
                    stream: db.watchPlaylistSongs(p.id),
                    builder: (context, snap) => SongList(
                      songs: snap.data ?? <Song>[],
                      emptyText: tr('القائمة فاضية. ضيف أغاني من قايمة ⋮ جنب أي أغنية.'),
                      onRemove: (s) => db.removeFromPlaylist(p.id, s.id),
                      selectable: false,
                    ),
                  ),
                  onPlayAll: () async {
                    final songs = await db.watchPlaylistSongs(p.id).first;
                    if (songs.isNotEmpty && context.mounted) playFrom(context, songs, 0);
                  },
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) => _menu(context, p, v),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'rename', child: Text(tr('تغيير الاسم'))),
                    PopupMenuItem(value: 'delete', child: Text(tr('حذف القائمة'))),
                  ],
                ),
              ),
                ],
              );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _menu(BuildContext context, PlaylistInfo p, String v) async {
    if (v == 'rename') {
      final name = await askPlaylistName(context, initial: p.name);
      if (name != null) await db.renamePlaylist(p.id, name);
    } else if (v == 'delete') {
      final ok = await confirmDelete(context, p.name);
      if (ok) await db.deletePlaylist(p.id);
    }
  }
}

Future<bool> confirmDelete(BuildContext context, String name) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('حذف "$name"؟')),
      content: Text(tr('القائمة بس هتتحذف، الأغاني هتفضل على موبايلك.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حذف'))),
      ],
    ),
  );
  return res ?? false;
}

class PlaylistPage extends StatelessWidget {
  const PlaylistPage({super.key, required this.id, required this.name});

  final int id;
  final String name;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchPlaylistSongs(id),
      builder: (context, snap) {
        final songs = snap.data ?? <Song>[];
        return Scaffold(
          appBar: AppBar(
            title: Text(name),
            actions: [
              IconButton(
                tooltip: tr('تشغيل الكل'),
                icon: Icon(Icons.play_arrow_rounded),
                onPressed: songs.isEmpty ? null : () => playFrom(context, songs, 0),
              ),
            ],
          ),
          body: SongList(
            songs: songs,
            emptyText: tr('القائمة فاضية. ضيف أغاني من قايمة ⋮ جنب أي أغنية.'),
            onRemove: (s) => db.removeFromPlaylist(id, s.id),
            selectable: false,
          ),
        );
      },
    );
  }
}
