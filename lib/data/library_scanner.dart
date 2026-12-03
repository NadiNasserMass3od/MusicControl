import 'package:drift/drift.dart' show Value;
import 'package:on_audio_query_pluse/on_audio_query_pluse.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/arabic_normalizer.dart';
import 'database.dart';

/// Reads the phone's audio files from MediaStore into the local database.
/// Only files already on the phone; nothing is downloaded.
class LibraryScanner {
  LibraryScanner(this.db);

  final AppDatabase db;
  final OnAudioQuery _query = OnAudioQuery();

  /// True when the app may read audio files. Android 13+ uses the audio
  /// permission, older versions use storage.
  Future<bool> hasPermission() async {
    return await Permission.audio.isGranted || await Permission.storage.isGranted;
  }

  Future<bool> requestPermission() async {
    if (await Permission.audio.request().isGranted) return true;
    return await Permission.storage.request().isGranted;
  }

  /// Scans MediaStore and updates the database. Returns the number of songs.
  Future<int> scan() async {
    final found = await _query.querySongs(
      sortType: null,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );
    final keep = <int>{};
    for (final s in found) {
      // Skip ringtones, notifications and very short clips.
      if ((s.duration ?? 0) < 30000) continue;
      if (s.isMusic == false) continue;
      final title = (s.title).trim().isEmpty ? s.displayNameWOExt : s.title;
      final artist = _clean(s.artist);
      final album = _clean(s.album);
      final path = s.data;
      final folder = _folderName(path);
      final extra = '${s.displayNameWOExt} $folder';
      keep.add(s.id);
      await db.upsertSong(
        SongsCompanion(
          id: Value(s.id),
          title: Value(title),
          artist: Value(artist),
          album: Value(album),
          albumId: Value(s.albumId),
          extraTags: Value(extra),
          path: Value(path),
          durationMs: Value(s.duration ?? 0),
          trackNo: Value(s.track),
          dateAddedSec: Value(s.dateAdded ?? 0),
          titleN: Value(normalizeArabic(title)),
          artistN: Value(normalizeArabic(artist)),
          albumN: Value(normalizeArabic(album)),
          extraN: Value(normalizeArabic(extra)),
        ),
      );
    }
    await db.deleteSongsNotIn(keep);
    return keep.length;
  }

  // MediaStore returns "<unknown>" when a tag is missing.
  String _clean(String? v) {
    final t = (v ?? '').trim();
    return t == '<unknown>' ? '' : t;
  }

  String _folderName(String path) {
    final parts = path.split('/');
    return parts.length >= 2 ? parts[parts.length - 2] : '';
  }
}
