import 'dart:async';

import 'package:drift/drift.dart' show Value;

import '../core/arabic_normalizer.dart';
import '../core/settings.dart';
import '../main.dart';
import 'database.dart';
import 'lyrics_service.dart';
import 'queries.dart';

/// Puts the lyrics that are already on the phone (a .lrc file next to the song
/// or inside an MP3 tag) into the search index, so lyrics search works over the
/// whole library and not only for songs whose lyrics page was opened.
/// Nothing is downloaded. Each song is checked once.
class LyricsIndexer {
  static bool _running = false;

  static Future<void> run() async {
    if (_running) return;
    _running = true;
    try {
      final service = LyricsService();
      final ids = await db.songIdsWithoutLyrics();
      var n = 0;
      for (final id in ids) {
        if (AppSettings.lyricsChecked.contains(id)) continue;
        final song = await db.songById(id);
        if (song == null) continue;
        final r = await service.loadLocal(song);
        AppSettings.lyricsChecked.add(id);
        if (r != null) {
          await db.saveLyrics(
            LyricsCompanion(
              songId: Value(id),
              plain: Value(r.plain),
              synced: Value(r.synced),
              source: Value(r.source),
              fetchedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
              textN: Value(normalizeArabic('${song.title} ${song.artist} ${r.plain}')),
            ),
          );
        }
        n++;
        // Let the UI breathe.
        if (n % 15 == 0) await Future<void>.delayed(const Duration(milliseconds: 5));
        if (n % 300 == 0) await AppSettings.saveLyricsChecked();
      }
      await AppSettings.saveLyricsChecked();
    } catch (_) {
      // Indexing is best effort.
    } finally {
      _running = false;
    }
  }
}
