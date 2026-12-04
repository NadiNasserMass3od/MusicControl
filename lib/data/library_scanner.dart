import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart' show PlatformException;
import 'package:on_audio_query_pluse/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/arabic_normalizer.dart';
import '../core/settings.dart';
import 'database.dart';

/// Thrown by [LibraryScanner.scan] when audio access is not (or no longer) granted.
class PermissionLostException implements Exception {
  @override
  String toString() => 'PermissionLostException';
}

/// Reads the phone's audio files from MediaStore into the local database.
/// Only files already on the phone; nothing is downloaded.
class LibraryScanner {
  LibraryScanner(this.db);

  final AppDatabase db;
  final OnAudioQuery _query = OnAudioQuery();

  /// True when the app may read audio files. Asks the audio plugin itself,
  /// because it knows which permission its Android version needs.
  Future<bool> hasPermission() => _query.permissionsStatus();

  /// Shows the system permission dialog. Returns true when granted.
  Future<bool> requestPermission() => _query.permissionsRequest();

  /// True when Android will no longer show the dialog (denied with
  /// "don't ask again"), so only the app settings can fix it.
  Future<bool> isBlockedForever() async {
    return await Permission.audio.isPermanentlyDenied ||
        await Permission.storage.isPermanentlyDenied;
  }

  /// Opens this app's system settings page.
  Future<bool> openSettings() => openAppSettings();

  /// Scans MediaStore and updates the database. Returns the number of songs.
  /// Throws [PermissionLostException] when the permission is missing.
  Future<int> scan() async {
    // The plugin answers a query without permission with an error AND still
    // runs the query, replying twice. That can kill the app, so never call it
    // unless the status says granted.
    if (!await hasPermission()) throw PermissionLostException();
    final List<SongModel> found;
    try {
      found = await _query.querySongs(
        sortType: null,
        orderType: OrderType.ASC_OR_SMALLER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );
    } on PlatformException catch (e) {
      if (e.code == 'MissingPermissions') throw PermissionLostException();
      rethrow;
    }
    final keep = <int>{};
    final rows = <SongsCompanion>[];
    for (final s in found) {
      // Skip ringtones, notifications and very short clips.
      if ((s.duration ?? 0) < 30000) continue;
      if (s.isMusic == false) continue;
      final ext = s.data.toLowerCase();
      if (const ['.mp4', '.mkv', '.avi', '.mov', '.3gp', '.webm', '.flv', '.wmv']
          .any(ext.endsWith)) {
        continue;
      }
      var title = (s.title).trim().isEmpty ? s.displayNameWOExt : s.title;
      // No real title tag: the file name stands in, make it readable.
      if (title == s.displayNameWOExt) title = title.replaceAll('_', ' ').trim();
      final artist = _clean(s.artist);
      final album = _clean(s.album);
      final path = s.data;
      final folder = _folderName(path);
      final extra = '${s.displayNameWOExt} $folder';
      keep.add(s.id);
      rows.add(
        SongsCompanion(
          id: Value(s.id),
          title: Value(title),
          artist: Value(artist),
          album: Value(album),
          albumId: Value(s.albumId),
          extraTags: Value(extra),
          folder: Value(_dirOf(path)),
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
    // One transaction: much faster than one write per statement.
    await db.transaction(() async {
      for (final r in rows) {
        await db.upsertSong(r);
      }
      await db.deleteSongsNotIn(keep);
    });
    await db.applyHiddenFolders(
      AppSettings.hiddenFolders.value,
      AppSettings.hiddenFoldersFlat.value,
    );
    return keep.length;
  }

  // MediaStore returns "<unknown>" when a tag is missing.
  String _clean(String? v) {
    final t = (v ?? '').trim();
    return t == '<unknown>' ? '' : t;
  }

  String _dirOf(String path) {
    final i = path.lastIndexOf('/');
    return i <= 0 ? '' : path.substring(0, i);
  }

  String _folderName(String path) {
    final parts = path.split('/');
    return parts.length >= 2 ? parts[parts.length - 2] : '';
  }
}
