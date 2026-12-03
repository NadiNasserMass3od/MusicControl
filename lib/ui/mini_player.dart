import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/messages.dart';
import '../core/settings.dart';
import '../main.dart';
import 'now_playing_page.dart';
import 'queue_page.dart';

/// Pill-shaped player bar: cover, title, previous, play/pause, next, queue.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, this.force = false});

  /// Ignore the "show mini player" setting (used by the app-wide bar).
  final bool force;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.showMiniPlayer,
      builder: (context, show, _) => !show
          ? const SizedBox.shrink()
          : ValueListenableBuilder<bool>(
              valueListenable: audioReady,
              builder: (context, ready, _) =>
                  ready ? _bar(context) : const SizedBox.shrink(),
            ),
    );
  }

  Widget _cover(MediaItem item, ColorScheme scheme) {
    final id = item.extras?['songId'];
    final fallback = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.6),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.music_note_rounded, size: 22, color: scheme.primary),
    );
    if (id is! int) return fallback;
    return SizedBox(
      width: 44,
      height: 44,
      child: QueryArtworkWidget(
        id: id,
        type: ArtworkType.AUDIO,
        size: 120,
        artworkWidth: 44,
        artworkHeight: 44,
        artworkBorder: BorderRadius.circular(22),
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
        if (item == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Material(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(32),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => navKey.currentState?.push(
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/now'),
                  builder: (_) => const NowPlayingPage(),
                ),
              ),
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    const SizedBox(width: 10),
                    _cover(item, scheme),
                    const SizedBox(width: 12),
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
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          Text(
                            item.artist ?? 'فنان غير معروف',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onPrimaryContainer,
                      icon: const Icon(Icons.skip_previous_rounded),
                      onPressed: audioHandler.skipToPrevious,
                    ),
                    StreamBuilder<PlaybackState>(
                      stream: audioHandler.playbackState,
                      builder: (context, snap) {
                        final playing = snap.data?.playing ?? false;
                        return IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 34,
                          color: scheme.onPrimaryContainer,
                          icon: Icon(
                            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          ),
                          onPressed: playing ? audioHandler.pause : audioHandler.play,
                        );
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onPrimaryContainer,
                      icon: const Icon(Icons.skip_next_rounded),
                      onPressed: audioHandler.skipToNext,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onPrimaryContainer,
                      icon: const Icon(Icons.queue_music_rounded),
                      onPressed: () => navKey.currentState?.push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/queue'),
                          builder: (_) => const QueuePage(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
