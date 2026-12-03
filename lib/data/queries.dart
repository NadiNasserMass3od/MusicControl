import 'package:drift/drift.dart';

import 'database.dart';

class PlaylistInfo {
  const PlaylistInfo(this.id, this.name, this.count);
  final int id;
  final String name;
  final int count;
}

class SongCount {
  const SongCount(this.song, this.count);
  final Song song;
  final int count;
}

/// Read and write helpers on top of the generated database.
extension AppQueries on AppDatabase {
  int get _now => DateTime.now().millisecondsSinceEpoch;

  // Songs ---------------------------------------------------------------

  Stream<List<Song>> watchAllSongs() {
    return (select(songs)..orderBy([(t) => OrderingTerm.asc(t.title)])).watch();
  }

  Stream<List<Song>> watchRecentSongs() {
    return (select(songs)
          ..orderBy([(t) => OrderingTerm.desc(t.dateAddedSec)])
          ..limit(200))
        .watch();
  }

  /// Songs for [ids], in the same order as [ids].
  Future<List<Song>> songsByIds(List<int> ids) async {
    if (ids.isEmpty) return [];
    final rows = await (select(songs)..where((t) => t.id.isIn(ids))).get();
    final byId = {for (final s in rows) s.id: s};
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  // Plays ---------------------------------------------------------------

  Future<void> recordPlay(int songId) async {
    await into(plays).insert(
      PlaysCompanion.insert(songId: songId, playedAtMs: _now),
    );
  }

  Stream<List<SongCount>> watchMostPlayed() {
    return customSelect(
      'SELECT s.*, COUNT(p.id) AS cnt FROM songs s '
      'JOIN plays p ON p.song_id = s.id '
      'GROUP BY s.id ORDER BY cnt DESC, MAX(p.played_at_ms) DESC LIMIT 100',
      readsFrom: {songs, plays},
    ).watch().map(
          (rows) => rows
              .map((r) => SongCount(songs.map(r.data), r.read<int>('cnt')))
              .toList(),
        );
  }

  // Playlists -----------------------------------------------------------

  Stream<List<PlaylistInfo>> watchPlaylists() {
    return customSelect(
      'SELECT p.id AS id, p.name AS name, COUNT(ps.song_id) AS cnt '
      'FROM playlists p LEFT JOIN playlist_songs ps ON ps.playlist_id = p.id '
      'GROUP BY p.id ORDER BY p.created_at_ms DESC',
      readsFrom: {playlists, playlistSongs},
    ).watch().map(
          (rows) => rows
              .map((r) => PlaylistInfo(
                    r.read<int>('id'),
                    r.read<String>('name'),
                    r.read<int>('cnt'),
                  ))
              .toList(),
        );
  }

  Future<int> createPlaylist(String name) {
    return into(playlists).insert(
      PlaylistsCompanion.insert(name: name.trim(), createdAtMs: _now),
    );
  }

  Future<void> renamePlaylist(int id, String name) async {
    await (update(playlists)..where((t) => t.id.equals(id)))
        .write(PlaylistsCompanion(name: Value(name.trim())));
  }

  Future<void> deletePlaylist(int id) async {
    await transaction(() async {
      await (delete(playlistSongs)..where((t) => t.playlistId.equals(id))).go();
      await (delete(playlists)..where((t) => t.id.equals(id))).go();
    });
  }

  /// Adds songs to the end of a playlist. Songs already in it are skipped.
  /// Returns how many were added.
  Future<int> addSongsToPlaylist(int playlistId, List<int> songIds) {
    return transaction(() async {
      final maxRow = await customSelect(
        'SELECT COALESCE(MAX(position), -1) AS m FROM playlist_songs '
        'WHERE playlist_id = ?',
        variables: [Variable<int>(playlistId)],
        readsFrom: {playlistSongs},
      ).getSingle();
      var position = maxRow.read<int>('m') + 1;
      var added = 0;
      for (final id in songIds) {
        final existing = await (select(playlistSongs)
              ..where((t) => t.playlistId.equals(playlistId) & t.songId.equals(id)))
            .getSingleOrNull();
        if (existing != null) continue;
        await into(playlistSongs).insert(
          PlaylistSongsCompanion.insert(
            playlistId: playlistId,
            songId: id,
            position: position,
            addedAtMs: _now,
          ),
        );
        position++;
        added++;
      }
      return added;
    });
  }

  Future<void> removeFromPlaylist(int playlistId, int songId) async {
    await (delete(playlistSongs)
          ..where((t) => t.playlistId.equals(playlistId) & t.songId.equals(songId)))
        .go();
  }

  Stream<List<Song>> watchPlaylistSongs(int playlistId) {
    final q = select(songs).join([
      innerJoin(playlistSongs, playlistSongs.songId.equalsExp(songs.id)),
    ])
      ..where(playlistSongs.playlistId.equals(playlistId))
      ..orderBy([OrderingTerm.asc(playlistSongs.position)]);
    return q.watch().map((rows) => rows.map((r) => r.readTable(songs)).toList());
  }

  // Lyrics --------------------------------------------------------------

  Future<Lyric?> getLyrics(int songId) {
    return (select(lyrics)..where((t) => t.songId.equals(songId)))
        .getSingleOrNull();
  }

  /// Songs that have saved lyrics, by title.
  Stream<List<Song>> watchSongsWithLyrics() {
    final q = select(songs).join([
      innerJoin(lyrics, lyrics.songId.equalsExp(songs.id)),
    ])
      ..orderBy([OrderingTerm.asc(songs.title)]);
    return q.watch().map((rows) => rows.map((r) => r.readTable(songs)).toList());
  }

  Future<void> deleteLyrics(int songId) async {
    await (delete(lyrics)..where((t) => t.songId.equals(songId))).go();
    await customStatement('DELETE FROM lyrics_fts WHERE rowid = ?', [songId]);
  }

  Stream<int> watchLyricsCount() {
    final count = lyrics.songId.count();
    return (selectOnly(lyrics)..addColumns([count]))
        .watchSingle()
        .map((r) => r.read(count) ?? 0);
  }
}
