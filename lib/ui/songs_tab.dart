import 'package:flutter/material.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';
import 'widgets.dart';

/// A scrolling list of songs; tapping plays the whole list from that song.
/// [rail] adds the letter index on the edge (for lists sorted by name).
class SongList extends StatelessWidget {
  const SongList({
    super.key,
    required this.songs,
    this.emptyText = 'مفيش أغاني لسه',
    this.onRemove,
    this.rail = false,
  });

  final List<Song> songs;
  final String emptyText;
  final void Function(Song song)? onRemove;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(emptyText, textAlign: TextAlign.center),
        ),
      );
    }
    return IndexedListView(
      count: songs.length,
      showRail: rail,
      nameOf: (i) => songs[i].title,
      itemBuilder: (context, i) => SongTile(
        song: songs[i],
        onTap: () => playFrom(context, songs, i),
        onRemove: onRemove == null ? null : () => onRemove!(songs[i]),
      ),
    );
  }
}

/// All songs, sorted as the user chose.
class SongsTab extends StatelessWidget {
  const SongsTab({super.key});

  static List<Song> sorted(List<Song> songs, String by) {
    final list = [...songs];
    switch (by) {
      case 'artist':
        list.sort((a, b) => a.artist.compareTo(b.artist));
      case 'added':
        list.sort((a, b) => b.dateAddedSec.compareTo(a.dateAddedSec));
      case 'duration':
        list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
      default:
        list.sort((a, b) => a.title.compareTo(b.title));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) {
        final all = snap.data ?? const <Song>[];
        return ValueListenableBuilder<String>(
          valueListenable: AppSettings.songSort,
          builder: (context, by, _) {
            final songs = sorted(all, by);
            return Column(
              children: [
                SortRow(
                  options: const {
                    'title': 'الاسم',
                    'artist': 'الفنان',
                    'added': 'الأحدث إضافة',
                    'duration': 'الأطول',
                  },
                  value: by,
                  onSelected: AppSettings.setSongSort,
                  trailing: [
                    Text('${songs.length} أغنية', style: Theme.of(context).textTheme.bodySmall),
                    IconButton(
                      tooltip: 'تشغيل عشوائي',
                      icon: const Icon(Icons.shuffle_rounded),
                      onPressed: songs.isEmpty
                          ? null
                          : () {
                              final shuffled = [...songs]..shuffle();
                              playFrom(context, shuffled, 0);
                            },
                    ),
                  ],
                ),
                Expanded(
                  child: SongList(
                    songs: songs,
                    rail: by == 'title',
                    emptyText: 'مفيش أغاني لسه. حط ملفات موسيقى على الموبايل واضغط تحديث المكتبة.',
                  ),
                ),
              ],
            );
          },
        );
      },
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
          itemExtent: Gap.row,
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

class FavoritesTab extends StatelessWidget {
  const FavoritesTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<int>>(
      valueListenable: AppSettings.favorites,
      builder: (context, ids, _) => FutureBuilder<List<Song>>(
        key: ValueKey(ids.length),
        future: db.songsByIds(ids.toList()),
        builder: (context, snap) => SongList(
          songs: snap.data ?? const <Song>[],
          emptyText: 'لسه مفيش أغاني مفضلة. اضغط على القلب في شاشة التشغيل.',
        ),
      ),
    );
  }
}
