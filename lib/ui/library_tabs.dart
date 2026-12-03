import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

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

class AlbumsTab extends StatelessWidget {
  const AlbumsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) {
        final groups = _groupSongs(
          snap.data ?? const <Song>[],
          (s) => s.album,
          'ألبوم غير معروف',
          (s) => s.artist.isEmpty ? 'فنان غير معروف' : s.artist,
        );
        return _GroupList(groups: groups, artwork: true);
      },
    );
  }
}

class ArtistsTab extends StatelessWidget {
  const ArtistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) {
        final groups = _groupSongs(
          snap.data ?? const <Song>[],
          (s) => s.artist,
          'فنان غير معروف',
          (s) => '',
        );
        return _GroupList(groups: groups, artwork: false);
      },
    );
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({required this.groups, required this.artwork});

  final List<_Group> groups;
  final bool artwork;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const Center(child: Text('مفيش حاجة لسه'));
    return ListView.builder(
      itemCount: groups.length,
      itemExtent: 64,
      itemBuilder: (context, i) {
        final g = groups[i];
        final count = '${g.songs.length} أغنية';
        return ListTile(
          leading: SizedBox(
            width: 48,
            height: 48,
            child: artwork
                ? QueryArtworkWidget(
                    id: g.songs.first.id,
                    type: ArtworkType.AUDIO,
                    size: 100,
                    artworkWidth: 48,
                    artworkHeight: 48,
                    artworkBorder: BorderRadius.circular(6),
                    nullArtworkWidget: const Icon(Icons.album_rounded),
                  )
                : const Icon(Icons.person_rounded),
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
