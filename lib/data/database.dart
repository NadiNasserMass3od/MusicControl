import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Songs read from MediaStore. [id] is the MediaStore audio id.
/// The *N columns hold the Arabic-normalised text used for search.
class Songs extends Table {
  IntColumn get id => integer()();
  TextColumn get title => text()();
  TextColumn get artist => text().withDefault(const Constant(''))();
  TextColumn get album => text().withDefault(const Constant(''))();
  IntColumn get albumId => integer().nullable()();
  TextColumn get genre => text().withDefault(const Constant(''))();
  TextColumn get extraTags => text().withDefault(const Constant(''))();
  TextColumn get path => text()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  IntColumn get trackNo => integer().nullable()();
  IntColumn get dateAddedSec => integer().withDefault(const Constant(0))();
  TextColumn get titleN => text().withDefault(const Constant(''))();
  TextColumn get artistN => text().withDefault(const Constant(''))();
  TextColumn get albumN => text().withDefault(const Constant(''))();
  TextColumn get extraN => text().withDefault(const Constant(''))();

  /// Folder the file is in, and whether the user hid that folder.
  TextColumn get folder => text().withDefault(const Constant(''))();
  BoolColumn get hidden => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  IntColumn get createdAtMs => integer()();
}

class PlaylistSongs extends Table {
  IntColumn get playlistId => integer().references(Playlists, #id)();
  IntColumn get songId => integer().references(Songs, #id)();
  IntColumn get position => integer()();
  IntColumn get addedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {playlistId, songId};
}

/// One row per play that counted (see the play-counting rule in the player).
class Plays extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get songId => integer().references(Songs, #id)();
  IntColumn get playedAtMs => integer()();
}

/// Lyrics saved on the phone. [source] is one of: tag, lrc, lrclib, lyricsovh.
class Lyrics extends Table {
  IntColumn get songId => integer().references(Songs, #id)();
  TextColumn get plain => text().withDefault(const Constant(''))();
  TextColumn get synced => text().nullable()();
  TextColumn get source => text()();
  IntColumn get fetchedAtMs => integer()();
  TextColumn get textN => text().withDefault(const Constant(''))();

  /// Filled for lyrics typed in by hand.
  TextColumn get title => text().nullable()();
  TextColumn get artistName => text().nullable()();
  TextColumn get releaseYear => text().nullable()();

  @override
  Set<Column> get primaryKey => {songId};
}

@DriftDatabase(tables: [Songs, Playlists, PlaylistSongs, Plays, Lyrics])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'music_control'));

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          // Search indexes over the already-normalised text.
          // rowid of songs_fts = songs.id, rowid of lyrics_fts = lyrics.song_id.
          await customStatement(
            'CREATE VIRTUAL TABLE songs_fts USING fts5('
            'title_n, artist_n, album_n, extra_n)',
          );
          await customStatement(
            'CREATE VIRTUAL TABLE lyrics_fts USING fts5(text_n)',
          );
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(lyrics, lyrics.title);
            await m.addColumn(lyrics, lyrics.artistName);
            await m.addColumn(lyrics, lyrics.releaseYear);
          }
          if (from < 3) {
            await m.addColumn(songs, songs.folder);
            await m.addColumn(songs, songs.hidden);
          }
        },
      );

  /// Inserts or replaces a song and its search row.
  Future<void> upsertSong(SongsCompanion s) async {
    await into(songs).insertOnConflictUpdate(s);
    final id = s.id.value;
    await customStatement('DELETE FROM songs_fts WHERE rowid = ?', [id]);
    await customStatement(
      'INSERT INTO songs_fts(rowid, title_n, artist_n, album_n, extra_n) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        id,
        s.titleN.value,
        s.artistN.value,
        s.albumN.value,
        s.extraN.value,
      ],
    );
  }

  /// Saves lyrics and their search row.
  Future<void> saveLyrics(LyricsCompanion l) async {
    await into(lyrics).insertOnConflictUpdate(l);
    final id = l.songId.value;
    await customStatement('DELETE FROM lyrics_fts WHERE rowid = ?', [id]);
    await customStatement(
      'INSERT INTO lyrics_fts(rowid, text_n) VALUES (?, ?)',
      [id, l.textN.value],
    );
  }

  /// Marks songs hidden. [tree] hides a folder with everything under it,
  /// [exact] hides only the songs sitting directly in that folder.
  Future<void> applyHiddenFolders(Set<String> tree, Set<String> exact) async {
    await customStatement('UPDATE songs SET hidden = 0 WHERE hidden = 1');
    for (final f in tree) {
      // The folder and everything under it.
      await customUpdate(
        "UPDATE songs SET hidden = 1 WHERE folder = ?1 OR substr(folder, 1, length(?2)) = ?2",
        variables: [Variable<String>(f), Variable<String>('$f/')],
        updates: {songs},
      );
    }
    for (final f in exact) {
      await customUpdate(
        'UPDATE songs SET hidden = 1 WHERE folder = ?1',
        variables: [Variable<String>(f)],
        updates: {songs},
      );
    }
    // Make streams re-read.
    await customUpdate('UPDATE songs SET hidden = hidden WHERE 0', updates: {songs});
  }

  /// Song ids matching an already-built FTS query (see buildFtsQuery).
  Future<List<int>> searchSongIds(String ftsQuery) async {
    final rows = await customSelect(
      'SELECT rowid AS id FROM songs_fts WHERE songs_fts MATCH ? ORDER BY rank',
      variables: [Variable<String>(ftsQuery)],
    ).get();
    return rows.map((r) => r.read<int>('id')).toList();
  }

  Future<List<int>> searchLyricsSongIds(String ftsQuery) async {
    final rows = await customSelect(
      'SELECT rowid AS id FROM lyrics_fts WHERE lyrics_fts MATCH ? ORDER BY rank',
      variables: [Variable<String>(ftsQuery)],
    ).get();
    return rows.map((r) => r.read<int>('id')).toList();
  }

  /// Removes songs that are no longer on the phone, with their search rows.
  Future<void> deleteSongsNotIn(Set<int> keepIds) async {
    final existing = await (selectOnly(songs)..addColumns([songs.id])).get();
    for (final row in existing) {
      final id = row.read(songs.id)!;
      if (keepIds.contains(id)) continue;
      await (delete(songs)..where((t) => t.id.equals(id))).go();
      await customStatement('DELETE FROM songs_fts WHERE rowid = ?', [id]);
    }
  }
}
