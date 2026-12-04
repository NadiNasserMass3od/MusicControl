import 'dart:io';
import '../core/i18n.dart';
import 'design.dart';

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
    this.selectable = true,
  });

  final List<Song> songs;
  final String emptyText;
  final void Function(Song song)? onRemove;
  final bool rail;

  /// Long press picks rows. Off on screens that have no selection bar.
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) {
      return EmptyState(icon: Icons.music_note_rounded, text: emptyText);
    }
    return ValueListenableBuilder<int>(
            valueListenable: selectionTick,
            builder: (context, _, __) => SelectableScopeRegistrar(
              scope: SelectableScope(
                songIds: selectable ? [for (final s in songs) s.id] : const [],
              ),
              child: IndexedListView(
              count: songs.length,
              showRail: rail,
              nameOf: (i) => songs[i].title,
              itemBuilder: (context, i) {
                final song = songs[i];
                return SongTile(
                  song: song,
                  selected: selection.hasSong(song.id),
                  selecting: selectable && selection.active,
                  onLongPress: selectable
                      ? () {
                          selection.toggleSong(song.id);
                          selectionChanged();
                        }
                      : null,
                  onTap: () {
                    if (selectable && selection.active) {
                      selection.toggleSong(song.id);
                      selectionChanged();
                      return;
                    }
                    playFrom(context, songs, i);
                  },
                  onRemove: onRemove == null ? null : () => onRemove!(song),
                );
              },
            ),
            ),
          );
  }
}

/// All songs, sorted as the user chose.
class SongsTab extends StatelessWidget {
  const SongsTab({super.key});

  static final Map<int, int> _sizes = {};

  /// File size in bytes (cached).
  static int sizeOf(Song s) {
    return _sizes.putIfAbsent(s.id, () {
      try {
        return File(s.path).lengthSync();
      } catch (_) {
        return 0;
      }
    });
  }

  static List<Song> sorted(List<Song> songs, String by) {
    final list = [...songs];
    switch (by) {
      case 'artist':
        list.sort((a, b) => a.artist.compareTo(b.artist));
      case 'album':
        list.sort((a, b) => a.album.compareTo(b.album));
      case 'added':
        list.sort((a, b) => b.dateAddedSec.compareTo(a.dateAddedSec));
      case 'duration':
        list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
      case 'size':
        list.sort((a, b) => sizeOf(b).compareTo(sizeOf(a)));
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
        final all = snap.data ?? <Song>[];
        return ValueListenableBuilder<String>(
          valueListenable: AppSettings.songSort,
          builder: (context, by, _) {
            final songs = sorted(all, by);
            return Column(
              children: [
                SortRow(
                  label: tr(songSortOptions[by] ?? ''),
                  countText: tr('${songs.length} أغنية'),
                  options: songSortOptions,
                  current: by,
                  onPick: AppSettings.setSongSort,
                  actions: [
                    rowAction(
                      context,
                      Icons.shuffle_rounded,
                      tr('تشغيل عشوائي'),
                      songs.isEmpty
                          ? null
                          : () => playFrom(context, [...songs]..shuffle(), 0),
                    ),
                  ],
                ),
                Expanded(
                  child: SongList(
                    songs: songs,
                    rail: by == 'title',
                    emptyText: tr('مفيش أغاني لسه. حط ملفات موسيقى على الموبايل واضغط تحديث المكتبة.'),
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
      builder: (context, snap) => SongList(songs: snap.data ?? <Song>[]),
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
        final rows = snap.data ?? <SongCount>[];
        if (rows.isEmpty) {
          return EmptyState(
            icon: Icons.bar_chart_rounded,
            text: 'لسه مفيش أغاني اتسمعت. الأغنية بتتحسب بعد ما تسمع 30 ثانية منها.',
          );
        }
        final songs = rows.map((r) => r.song).toList();
        return ListView.builder(
          itemCount: rows.length,
          itemExtent: Gap.row,
          itemBuilder: (context, i) => SongTile(
            song: rows[i].song,
            trailingText: tr('${rows[i].count} مرة'),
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
          songs: snap.data ?? <Song>[],
          emptyText: tr('لسه مفيش أغاني مفضلة. اضغط على القلب في شاشة التشغيل.'),
        ),
      ),
    );
  }
}
