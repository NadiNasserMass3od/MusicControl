import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'design.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/messages.dart';
import '../core/settings.dart';
import '../main.dart';
import 'now_playing_page.dart';
import 'queue_page.dart';

/// Pill-shaped player bar: cover, title, previous, play/pause, next, queue.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key, this.force = false});

  /// Ignore the "show mini player" setting (used by the app-wide bar).
  final bool force;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  /// The cover, so the player can grow its big cover out of the real place.
  final GlobalKey _artKey = GlobalKey();

  void _open() {
    final box = _artKey.currentContext?.findRenderObject() as RenderBox?;
    Rect? from;
    if (box != null && box.hasSize) from = box.localToGlobal(Offset.zero) & box.size;
    openPlayer(context, from: from);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.showMiniPlayer,
      builder: (context, show, _) => !show
          ? SizedBox.shrink()
          : ValueListenableBuilder<bool>(
              valueListenable: audioReady,
              builder: (context, ready, _) =>
                  ready ? _bar(context) : SizedBox.shrink(),
            ),
    );
  }

  Widget _cover(MediaItem item, ColorScheme scheme) {
    final id = item.extras?['songId'];
    final fallback = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.music_note_rounded, size: 22, color: scheme.onSurface),
    );
    return SizedBox(
      key: _artKey,
      width: 40,
      height: 40,
      child: id is! int
          ? fallback
          : QueryArtworkWidget(
              id: id,
              type: ArtworkType.AUDIO,
              size: 120,
              artworkWidth: 40,
              artworkHeight: 40,
              artworkBorder: BorderRadius.circular(12),
              nullArtworkWidget: fallback,
            ),
    );
  }

  Widget _bar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) return SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(32),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: _open,
                child: SizedBox(
                height: 58,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                  children: [
                    SizedBox(width: 10),
                    _cover(item, scheme),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          Text(
                            item.artist ?? tr('فنان غير معروف'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurface.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onSurface,
                      icon: Icon(Icons.skip_previous_rounded),
                      onPressed: audioHandler.skipToPrevious,
                    ),
                    StreamBuilder<PlaybackState>(
                      stream: audioHandler.playbackState,
                      builder: (context, snap) {
                        final playing = snap.data?.playing ?? false;
                        return IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 34,
                          color: scheme.onSurface,
                          icon: Icon(
                            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          ),
                          onPressed: playing ? audioHandler.pause : audioHandler.play,
                        );
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onSurface,
                      icon: Icon(Icons.skip_next_rounded),
                      onPressed: audioHandler.skipToNext,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onSurface,
                      icon: Icon(Icons.queue_music_rounded),
                      onPressed: () => navKey.currentState?.push(
                        MaterialPageRoute<void>(
                          settings: RouteSettings(name: '/queue'),
                          builder: (_) => QueuePage(),
                        ),
                      ),
                    ),
                    SizedBox(width: 6),
                  ],
                ),
                ),
                ),
              ),
            ),
        );
      },
    );
  }
}
