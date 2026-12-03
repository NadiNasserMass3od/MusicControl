import 'package:flutter/material.dart';

import '../core/settings.dart';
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
      itemExtent: 76,
      itemBuilder: (context, i) => SongTile(
        song: songs[i],
        onTap: () => playFrom(context, songs, i),
        onRemove: onRemove == null ? null : () => onRemove!(songs[i]),
      ),
    );
  }
}

/// Row above a list: count, sort menu and shuffle.
class ListHeader extends StatelessWidget {
  const ListHeader({
    super.key,
    required this.countText,
    this.sortMenu,
    this.onShuffle,
  });

  final String countText;
  final Widget? sortMenu;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(countText, style: Theme.of(context).textTheme.bodySmall),
          ),
          if (onShuffle != null)
            IconButton(
              tooltip: 'تشغيل عشوائي',
              icon: const Icon(Icons.shuffle_rounded),
              onPressed: onShuffle,
            ),
          if (sortMenu != null) sortMenu!,
        ],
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
                ListHeader(
                  countText: '${songs.length} أغنية',
                  onShuffle: songs.isEmpty
                      ? null
                      : () {
                          final shuffled = [...songs]..shuffle();
                          playFrom(context, shuffled, 0);
                        },
                  sortMenu: PopupMenuButton<String>(
                    tooltip: 'ترتيب',
                    icon: const Icon(Icons.sort_rounded),
                    initialValue: by,
                    onSelected: AppSettings.setSongSort,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'title', child: Text('الاسم')),
                      PopupMenuItem(value: 'artist', child: Text('الفنان')),
                      PopupMenuItem(value: 'added', child: Text('الأحدث إضافة')),
                      PopupMenuItem(value: 'duration', child: Text('الأطول')),
                    ],
                  ),
                ),
                Expanded(
                  child: SongList(
                    songs: songs,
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
          itemExtent: 76,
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
