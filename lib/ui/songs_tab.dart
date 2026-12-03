import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';

/// A scrolling list of songs; tapping plays the whole list from that song.
class SongList extends StatelessWidget {
  const SongList({
    super.key,
    required this.songs,
    this.emptyText = 'مفيش أغاني لسه',
    this.onRemove,
  });

  final List<Song> songs;
  final String emptyText;
  final void Function(Song song)? onRemove;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) return Center(child: Text(emptyText));
    return ListView.builder(
      itemCount: songs.length,
      itemExtent: 72,
      itemBuilder: (context, i) => SongTile(
        song: songs[i],
        onTap: () => playFrom(context, songs, i),
        onRemove: onRemove == null ? null : () => onRemove!(songs[i]),
      ),
    );
  }
}

/// All songs, sorted by title.
class SongsTab extends StatelessWidget {
  const SongsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => SongList(songs: snap.data ?? const <Song>[]),
    );
  }
}

class RecentTab extends StatelessWidget {
  const RecentTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchRecentSongs(),
      builder: (context, snap) => SongList(songs: snap.data ?? const <Song>[]),
    );
  }
}

class MostPlayedTab extends StatelessWidget {
  const MostPlayedTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<SongCount>>(
      stream: db.watchMostPlayed(),
      builder: (context, snap) {
        final rows = snap.data ?? const <SongCount>[];
        if (rows.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'لسه مفيش أغاني اتسمعت. الأغنية بتتحسب بعد ما تسمع 30 ثانية منها.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final songs = rows.map((r) => r.song).toList();
        return ListView.builder(
          itemCount: rows.length,
          itemExtent: 72,
          itemBuilder: (context, i) => SongTile(
            song: rows[i].song,
            trailingText: '${rows[i].count} مرة',
            onTap: () => playFrom(context, songs, i),
          ),
        );
      },
    );
  }
}
