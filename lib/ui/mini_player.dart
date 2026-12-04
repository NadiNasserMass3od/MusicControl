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
  double _from = 0;
  bool _pushed = false;

  void _start(DragStartDetails _) {
    // The notifier starts at 1 (open), so only trust it while a player exists.
    _from = playerSettle == null ? 0 : playerDrag.value;
    _pushed = false;
  }

  /// Pulling the bar up opens the player as the finger moves.
  void _update(DragUpdateDetails d) {
    final h = MediaQuery.of(context).size.height;
    _from = (_from - d.delta.dy / h).clamp(0.0, 1.0);
    if (_from <= 0) return;
    if (!_pushed) {
      _pushed = true;
      openPlayer(context, animateIn: false, from: _from);
      return;
    }
    playerDrag.value = _from;
  }

  void _end(DragEndDetails d) {
    final h = MediaQuery.of(context).size.height;
    final v = (d.primaryVelocity ?? 0) / h * -1;
    final open = v > 0.8 || (v.abs() <= 0.8 && playerDrag.value > 0.35);
    if (!_pushed) {
      if (open) openPlayer(context, animateIn: true);
      return;
    }
    playerSettle?.call(open ? 1 : 0, v);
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
        if (item == null) return SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(32),
              boxShadow: softShadow(scheme),
            ),
            child: Material(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(32),
            clipBehavior: Clip.antiAlias,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openPlayer(context),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: _start,
                onVerticalDragUpdate: _update,
                onVerticalDragEnd: _end,
                child: SizedBox(
                height: 64,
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
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          Text(
                            item.artist ?? tr('فنان غير معروف'),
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
                      icon: Icon(Icons.skip_next_rounded),
                      onPressed: audioHandler.skipToNext,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      color: scheme.onPrimaryContainer,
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
          ),
          ),
        );
      },
    );
  }
}
