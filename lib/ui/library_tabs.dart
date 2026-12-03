import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';
import 'songs_tab.dart';

class _Group {
  _Group(this.name, this.subtitle);
  final String name;
  final String subtitle;
  final List<Song> songs = [];
}

List<_Group> _groupSongs(
  List<Song> songs,
  String Function(Song) key,
  String unknown,
  String Function(Song) subtitleOf,
) {
  final map = <String, _Group>{};
  for (final s in songs) {
    final k = key(s).trim();
    final g = map.putIfAbsent(
      k,
      () => _Group(k.isEmpty ? unknown : k, subtitleOf(s)),
    );
    g.songs.add(s);
  }
  final out = map.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  return out;
}

/// Shared sort menu of albums, artists and folders.
Widget _groupSortMenu(String by) => PopupMenuButton<String>(
      tooltip: 'ترتيب',
      icon: const Icon(Icons.sort_rounded),
      initialValue: by,
      onSelected: AppSettings.setGroupSort,
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'name', child: Text('الاسم')),
        PopupMenuItem(value: 'count', child: Text('عدد الأغاني')),
      ],
    );

List<_Group> _sortGroups(List<_Group> groups, String by) {
  if (by == 'count') {
    groups.sort((a, b) => b.songs.length.compareTo(a.songs.length));
  }
  return groups;
}

class AlbumsTab extends StatelessWidget {
  const AlbumsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? const <Song>[],
              (s) => s.album,
              'ألبوم غير معروف',
              (s) => s.artist.isEmpty ? 'فنان غير معروف' : s.artist,
            ),
            by,
          );
          return Column(
            children: [
              ListHeader(
                countText: '${groups.length} ألبوم',
                sortMenu: _groupSortMenu(by),
              ),
              Expanded(child: _AlbumGrid(groups: groups)),
            ],
          );
        },
      ),
    );
  }
}

class ArtistsTab extends StatelessWidget {
  const ArtistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? const <Song>[],
              (s) => s.artist,
              'فنان غير معروف',
              (s) => '',
            ),
            by,
          );
          return Column(
            children: [
              ListHeader(
                countText: '${groups.length} فنان',
                sortMenu: _groupSortMenu(by),
              ),
              Expanded(
                child: _GroupList(
                  groups: groups,
                  artwork: false,
                  icon: Icons.person_outline_rounded,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The folders the music is in. Hidden folders (see settings) do not show.
class FoldersTab extends StatelessWidget {
  const FoldersTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final map = <String, _Group>{};
          for (final s in snap.data ?? const <Song>[]) {
            final parts = s.folder.split('/').where((p) => p.isNotEmpty).toList();
            final name = parts.isEmpty ? 'غير معروف' : parts.last;
            final parent = parts.length >= 2 ? parts[parts.length - 2] : '';
            map.putIfAbsent(s.folder, () => _Group(name, parent)).songs.add(s);
          }
          final groups = map.values.toList()
            ..sort((a, b) => a.name.compareTo(b.name));
          _sortGroups(groups, by);
          return Column(
            children: [
              ListHeader(
                countText: '${groups.length} مجلد',
                sortMenu: _groupSortMenu(by),
              ),
              Expanded(
                child: _GroupList(
                  groups: groups,
                  artwork: false,
                  icon: Icons.folder_outlined,
                  emptyText: 'مفيش مجلدات ظاهرة. تقدر تظهرها من الإعدادات > المجلدات.',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({
    required this.groups,
    required this.artwork,
    this.icon = Icons.person_outline_rounded,
    this.emptyText = 'مفيش حاجة لسه',
  });

  final List<_Group> groups;
  final bool artwork;
  final IconData icon;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return Center(child: Text(emptyText));
    return ListView.builder(
      itemCount: groups.length,
      itemExtent: 76,
      itemBuilder: (context, i) {
        final g = groups[i];
        final count = '${g.songs.length} أغنية';
        return ListTile(
          leading: SizedBox(
            width: 56,
            height: 56,
            child: artwork
                ? QueryArtworkWidget(
                    id: g.songs.first.id,
                    type: ArtworkType.AUDIO,
                    size: 100,
                    artworkWidth: 56,
                    artworkHeight: 56,
                    artworkBorder: BorderRadius.circular(14),
                    nullArtworkWidget: const Icon(Icons.album_rounded),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: Theme.of(context).colorScheme.primary),
                  ),
          ),
          title: Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            g.subtitle.isEmpty ? count : '${g.subtitle} • $count',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => GroupPage(title: g.name, songs: g.songs),
            ),
          ),
        );
      },
    );
  }
}

/// Songs of one album or artist.
class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.title, required this.songs});

  final String title;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'تشغيل الكل',
            icon: const Icon(Icons.play_arrow_rounded),
            onPressed: () => playFrom(context, songs, 0),
          ),
        ],
      ),
      body: SongList(songs: songs),
    );
  }
}

/// Albums as big covers, two per row.
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.groups});

  final List<_Group> groups;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const Center(child: Text('مفيش حاجة لسه'));
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.78,
      ),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => GroupPage(title: g.name, songs: g.songs),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => QueryArtworkWidget(
                    id: g.songs.first.id,
                    type: ArtworkType.AUDIO,
                    size: 400,
                    artworkWidth: c.maxWidth,
                    artworkHeight: c.maxHeight,
                    artworkFit: BoxFit.cover,
                    artworkBorder: BorderRadius.circular(20),
                    nullArtworkWidget: Container(
                      width: c.maxWidth,
                      height: c.maxHeight,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Icon(Icons.album_rounded, size: 56, color: scheme.primary),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                g.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                '${g.songs.length} أغنية',
                maxLines: 1,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}
