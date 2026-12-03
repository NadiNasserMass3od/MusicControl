import 'dart:async';

import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../main.dart';
import 'lyrics_page.dart';
import 'playlist_sheet.dart';

String formatDuration(int ms) {
  final total = ms ~/ 1000;
  final m = total ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

void showMessage(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Runs [action] once the audio service is up. Shows a message on failure.
Future<void> withAudio(BuildContext context, Future<void> Function() action) async {
  try {
    await ensureAudio().timeout(const Duration(seconds: 15));
    await action();
  } on TimeoutException {
    showMessage(context, 'خدمة الصوت لسه مابدأتش، جرب تاني بعد ثواني');
  } catch (e) {
    showMessage(context, 'تعذر التنفيذ: $e');
  }
}

/// Starts playing [songs] from [index].
Future<void> playFrom(BuildContext context, List<Song> songs, int index) {
  return withAudio(context, () => audioHandler.playQueue(songs, index));
}

/// One song row with artwork, a menu and optional extras.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    this.onTap,
    this.trailingText,
    this.subtitleText,
    this.onRemove,
  });

  final Song song;
  final VoidCallback? onTap;

  /// Shown instead of the duration (play count, "found in lyrics", ...).
  final String? trailingText;

  /// Replaces the artist line (the matching lyric line in search).
  final String? subtitleText;

  /// When set, the menu gets a "remove from this list" entry.
  final VoidCallback? onRemove;

  Widget _noArt(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          Icons.music_note_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: ValueListenableBuilder<bool>(
        valueListenable: AppSettings.showArtwork,
        builder: (context, show, _) => SizedBox(
        width: 56,
        height: 56,
        child: !show
            ? _noArt(context)
            : QueryArtworkWidget(
          id: song.id,
          type: ArtworkType.AUDIO,
          size: 200,
          artworkWidth: 56,
          artworkHeight: 56,
          artworkBorder: BorderRadius.circular(14),
          nullArtworkWidget: _noArt(context),
        ),
      ),
      ),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        subtitleText ?? (song.artist.isEmpty ? 'فنان غير معروف' : song.artist),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(trailingText ?? formatDuration(song.durationMs)),
          PopupMenuButton<String>(
            onSelected: (v) => _onMenu(context, v),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'next', child: Text('تشغيل بعد الأغنية الحالية')),
              const PopupMenuItem(value: 'queue', child: Text('إضافة لقائمة الانتظار')),
              const PopupMenuItem(value: 'playlist', child: Text('إضافة لقائمة تشغيل')),
              const PopupMenuItem(value: 'lyrics', child: Text('الكلمات')),
              if (onRemove != null)
                const PopupMenuItem(value: 'remove', child: Text('إزالة من القائمة')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(BuildContext context, String v) async {
    switch (v) {
      case 'next':
        await withAudio(context, () => audioHandler.playNext(song));
        showMessage(context, 'هتشتغل بعد الأغنية الحالية');
      case 'queue':
        await withAudio(context, () => audioHandler.addToQueue(song));
        showMessage(context, 'اتضافت لقائمة الانتظار');
      case 'playlist':
        await showAddToPlaylistSheet(context, [song.id]);
      case 'lyrics':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => LyricsPage(song: song)),
        );
      case 'remove':
        onRemove?.call();
    }
  }
}
