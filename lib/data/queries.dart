import 'package:drift/drift.dart';

import 'database.dart';

class PlaylistInfo {
  const PlaylistInfo(this.id, this.name, this.count);
  final int id;
  final String name;
  final int count;
}

class FolderInfo {
  const FolderInfo(this.path, this.count, this.hidden);
  final String path;
  final int count;
  final bool hidden;

  String get name {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }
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
    return (select(songs)
          ..where((t) => t.hidden.equals(false))
          ..orderBy([(t) => OrderingTerm.asc(t.title)]))
        .watch();
  }

  Stream<List<Song>> watchRecentSongs() {
    return (select(songs)
          ..where((t) => t.hidden.equals(false))
          ..orderBy([(t) => OrderingTerm.desc(t.dateAddedSec)])
          ..limit(200))
        .watch();
  }

  /// Songs for [ids], in the same order as [ids].
  Future<List<Song>> songsByIds(List<int> ids) async {
    if (ids.isEmpty) return [];
    final rows = await (select(songs)..where((t) => t.id.isIn(ids) & t.hidden.equals(false))).get();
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
      'JOIN plays p ON p.song_id = s.id WHERE s.hidden = 0 '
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

  /// The playlists that hold [songId], so a playlist row can show that the
  /// song playing right now is inside it.
  Stream<Set<int>> watchPlaylistsWithSong(int? songId) {
    if (songId == null) return Stream<Set<int>>.value(const <int>{});
    return (select(playlistSongs)..where((t) => t.songId.equals(songId)))
        .watch()
        .map((rows) => {for (final r in rows) r.playlistId});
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

  /// Folders with their song counts (hidden ones included), for the settings.
  /// Every folder path in the library, hidden ones included.
  Future<List<String>> folderPaths() async {
    final rows = await customSelect(
      "SELECT DISTINCT folder FROM songs WHERE folder <> ''",
      readsFrom: {songs},
    ).get();
    return [for (final r in rows) r.read<String>('folder')];
  }

  /// Every folder that has songs in it, with how many sit directly in it.
  /// Hidden songs are counted too: this feeds the hide screen.
  Future<List<FolderInfo>> allFolders() async {
    final rows = await customSelect(
      "SELECT folder, COUNT(*) AS cnt FROM songs WHERE folder <> '' GROUP BY folder",
      readsFrom: {songs},
    ).get();
    final out = [
      for (final r in rows) FolderInfo(r.read<String>('folder'), r.read<int>('cnt'), false),
    ];
    out.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return out;
  }

  /// The folders directly under [root], each with the song count of everything
  /// below it. Hidden songs are counted too: this feeds the hide screen.
  Future<List<FolderInfo>> foldersUnder(String root) async {
    final prefix = root.endsWith('/') ? root : '$root/';
    final rows = await customSelect(
      'SELECT folder, COUNT(*) AS cnt FROM songs WHERE folder LIKE ?1 GROUP BY folder',
      variables: [Variable<String>('$prefix%')],
      readsFrom: {songs},
    ).get();
    final counts = <String, int>{};
    for (final r in rows) {
      final folder = r.read<String>('folder');
      if (!folder.startsWith(prefix)) continue;
      final rest = folder.substring(prefix.length);
      if (rest.isEmpty) continue;
      final path = '$prefix${rest.split('/').first}';
      counts[path] = (counts[path] ?? 0) + r.read<int>('cnt');
    }
    final out = [for (final e in counts.entries) FolderInfo(e.key, e.value, false)];
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  /// Songs whose normalised title, artist, album or file name contains [q]
  /// anywhere (also inside a word).
  Future<List<int>> metaPhraseIds(String q) async {
    final rows = await customSelect(
      'SELECT id FROM songs WHERE hidden = 0 AND (title_n LIKE ?1 OR artist_n LIKE ?1 '
      'OR album_n LIKE ?1 OR extra_n LIKE ?1) ORDER BY title LIMIT 300',
      variables: [Variable<String>('%$q%')],
      readsFrom: {songs},
    ).get();
    return rows.map((r) => r.read<int>('id')).toList();
  }

  /// Songs whose saved lyrics contain [q] anywhere.
  Future<List<int>> lyricsPhraseIds(String q) async {
    final rows = await customSelect(
      'SELECT song_id FROM lyrics WHERE text_n LIKE ? LIMIT 300',
      variables: [Variable<String>('%$q%')],
      readsFrom: {lyrics},
    ).get();
    return rows.map((r) => r.read<int>('song_id')).toList();
  }

  /// Ids of songs that have no saved lyrics.
  Future<List<int>> songIdsWithoutLyrics() async {
    final rows = await customSelect(
      'SELECT id FROM songs WHERE id NOT IN (SELECT song_id FROM lyrics)',
      readsFrom: {songs, lyrics},
    ).get();
    return rows.map((r) => r.read<int>('id')).toList();
  }

  Future<Song?> songById(int id) {
    return (select(songs)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<int> watchLyricsCount() {
    final count = lyrics.songId.count();
    return (selectOnly(lyrics)..addColumns([count]))
        .watchSingle()
        .map((r) => r.read(count) ?? 0);
  }
}
