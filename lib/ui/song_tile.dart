import 'dart:async';
import '../core/i18n.dart';

import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../audio/audio_handler.dart' show NowPlaying, playingNow;
import '../main.dart';
import 'lyrics_page.dart';
import 'playlist_sheet.dart';
import 'widgets.dart';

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
    ..showSnackBar(SnackBar(content: Text(tr(text))));
}

/// Runs [action] once the audio service is up. Shows a message on failure.
Future<void> withAudio(BuildContext context, Future<void> Function() action) async {
  try {
    await ensureAudio().timeout(Duration(seconds: 15));
    await action();
  } on TimeoutException {
    showMessage(context, tr('خدمة الصوت لسه مابدأتش، جرب تاني بعد ثواني'));
  } catch (e) {
    showMessage(context, tr('تعذر التنفيذ: $e'));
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
    this.selected = false,
    this.selecting = false,
    this.onLongPress,
  });

  final Song song;
  final VoidCallback? onTap;

  /// Shown instead of the duration (play count, "found in lyrics", ...).
  final String? trailingText;

  /// Replaces the artist line (the matching lyric line in search).
  final String? subtitleText;

  /// When set, the menu gets a "remove from this list" entry.
  final VoidCallback? onRemove;

  /// Ticked while the user is picking several rows.
  final bool selected;

  /// True while rows are being picked at all, so every row shows its box.
  final bool selecting;

  /// Long press starts picking rows.
  final VoidCallback? onLongPress;

  Widget _noArt(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.music_note_rounded,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<NowPlaying?>(
      valueListenable: playingNow,
      builder: (context, now, _) {
        // The song that is playing keeps a tint on its row in every list.
        final playing = !selecting && !selected && now?.id != null && now!.id == song.id;
        return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
      ),
      child: ListTile(
      tileColor: playing ? scheme.primary.withValues(alpha: 0.10) : null,
      contentPadding: EdgeInsetsDirectional.only(start: Gap.page, end: 4),
      onTap: onTap,
      onLongPress: onLongPress,
      selected: selected,
      selectedTileColor: scheme.primary.withValues(alpha: 0.08),
      leading: PickTile(
        selecting: selecting,
        picked: selected,
        child: ValueListenableBuilder<bool>(
        valueListenable: AppSettings.showArtwork,
        builder: (context, show, _) => SizedBox(
        width: Gap.tile,
        height: Gap.tile,
        child: !show
            ? _noArt(context)
            : QueryArtworkWidget(
          id: song.id,
          type: ArtworkType.AUDIO,
          size: 200,
          artworkWidth: Gap.tile,
          artworkHeight: Gap.tile,
          artworkBorder: BorderRadius.circular(12),
          nullArtworkWidget: _noArt(context),
        ),
      ),
      ),
      ),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: playing ? scheme.primary : null,
        ),
      ),
      subtitle: Text(
        subtitleText ?? (song.artist.isEmpty ? tr('فنان غير معروف') : song.artist),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: playing ? TextStyle(color: scheme.primary) : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingText != null)
            Text(trailingText!, style: Theme.of(context).textTheme.bodySmall),
          PopupMenuButton<String>(
            onSelected: (v) => _onMenu(context, v),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'next', child: Text(tr('تشغيل بعد الأغنية الحالية'))),
              PopupMenuItem(value: 'queue', child: Text(tr('إضافة لقائمة الانتظار'))),
              PopupMenuItem(value: 'playlist', child: Text(tr('إضافة لقائمة تشغيل'))),
              PopupMenuItem(value: 'lyrics', child: Text(tr('الكلمات'))),
              PopupMenuItem(
                value: 'fav',
                child: Text(AppSettings.favorites.value.contains(song.id)
                    ? tr('إزالة من المفضلة')
                    : tr('إضافة للمفضلة')),
              ),
              if (onRemove != null)
                PopupMenuItem(value: 'remove', child: Text(tr('إزالة من القائمة'))),
            ],
          ),
        ],
      ),
      ),
    );
      },
    );
  }

  Future<void> _onMenu(BuildContext context, String v) async {
    switch (v) {
      case 'next':
        await withAudio(context, () => audioHandler.playNext(song));
        showMessage(context, tr('هتشتغل بعد الأغنية الحالية'));
      case 'queue':
        await withAudio(context, () => audioHandler.addToQueue(song));
        showMessage(context, tr('اتضافت لقائمة الانتظار'));
      case 'playlist':
        await showAddToPlaylistSheet(context, [song.id]);
      case 'lyrics':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => LyricsPage(song: song)),
        );
      case 'fav':
        await AppSettings.toggleFavorite(song.id);
      case 'remove':
        onRemove?.call();
    }
  }
}
