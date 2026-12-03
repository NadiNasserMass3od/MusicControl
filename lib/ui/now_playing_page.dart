import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_picker_page.dart';
import 'song_tile.dart' show withAudio, showMessage;
import 'lyrics_page.dart';
import 'queue_page.dart';

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  Future<void> _openLyrics(BuildContext context) async {
    final id = audioHandler.mediaItem.value?.extras?['songId'];
    if (id is! int) return;
    final songs = await db.songsByIds([id]);
    if (songs.isEmpty || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => LyricsPage(song: songs.first)),
    );
  }

  Future<void> _addNext(BuildContext context) async {
    final song = await Navigator.of(context).push<Song>(
      MaterialPageRoute<Song>(builder: (_) => const SongPickerPage()),
    );
    if (song == null || !context.mounted) return;
    await withAudio(context, () => audioHandler.playNext(song));
    showMessage(context, 'هتشتغل "${song.title}" بعد الأغنية دي، وبعدها القائمة تكمل زي ما هي');
  }

  Future<void> _sleep(BuildContext context) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in const [15, 30, 45, 60, 90])
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: Text('بعد $m دقيقة'),
                onTap: () => Navigator.pop(c, m),
              ),
            if (audioHandler.sleepUntil.value != null)
              ListTile(
                leading: const Icon(Icons.timer_off_outlined),
                title: const Text('إلغاء مؤقت النوم'),
                onTap: () => Navigator.pop(c, 0),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    audioHandler.setSleepTimer(choice == 0 ? null : Duration(minutes: choice));
    if (context.mounted) {
      showMessage(
        context,
        choice == 0 ? 'اتلغى مؤقت النوم' : 'الموسيقى هتقف بعد $choice دقيقة',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('يشتغل الآن'),
        actions: [
          ValueListenableBuilder<DateTime?>(
            valueListenable: audioHandler.sleepUntil,
            builder: (context, until, _) => IconButton(
              tooltip: 'مؤقت النوم',
              icon: Icon(
                until == null ? Icons.bedtime_outlined : Icons.bedtime_rounded,
                color: until == null ? null : Theme.of(context).colorScheme.primary,
              ),
              onPressed: () => _sleep(context),
            ),
          ),
          IconButton(
            tooltip: 'شغّل أغنية بعد دي',
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: () => _addNext(context),
          ),
          IconButton(
            tooltip: 'الكلمات',
            icon: const Icon(Icons.lyrics_rounded),
            onPressed: () => _openLyrics(context),
          ),
          IconButton(
            tooltip: 'قائمة الانتظار',
            icon: const Icon(Icons.queue_music_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const QueuePage()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        builder: (context, snap) {
          final item = snap.data;
          if (item == null) return const Center(child: Text('مفيش حاجة شغالة'));
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                _BigArt(songId: item.extras?['songId']),
                const Spacer(),
                Text(
                  item.title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  item.artist ?? 'فنان غير معروف',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                _SeekBar(duration: item.duration ?? Duration.zero),
                const SizedBox(height: 8),
                const _Controls(),
                const Spacer(),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.duration});

  final Duration duration;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final maxMs = widget.duration.inMilliseconds.toDouble();
    return StreamBuilder<Duration>(
      stream: AudioService.position,
      builder: (context, snap) {
        final posMs = (snap.data ?? Duration.zero).inMilliseconds.toDouble();
        final value = (_drag ?? posMs).clamp(0.0, maxMs <= 0 ? 1.0 : maxMs);
        return Column(
          children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: Slider(
                value: value,
                max: maxMs <= 0 ? 1.0 : maxMs,
                onChanged: (v) => setState(() => _drag = v),
                onChangeEnd: (v) {
                  audioHandler.seek(Duration(milliseconds: v.round()));
                  setState(() => _drag = null);
                },
              ),
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(Duration(milliseconds: value.round()))),
                  Text(_fmt(widget.duration)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PlaybackState>(
      stream: audioHandler.playbackState,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              StreamBuilder<bool>(
                stream: audioHandler.shuffleStream,
                builder: (context, snap) => IconButton(
                  tooltip: 'عشوائي',
                  icon: Icon(
                    Icons.shuffle_rounded,
                    color: (snap.data ?? false)
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  onPressed: audioHandler.toggleShuffle,
                ),
              ),
              IconButton(
                iconSize: 40,
                icon: const Icon(Icons.skip_previous_rounded),
                onPressed: audioHandler.skipToPrevious,
              ),
              const SizedBox(width: 16),
              IconButton.filled(
                iconSize: 48,
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: playing ? audioHandler.pause : audioHandler.play,
              ),
              const SizedBox(width: 16),
              IconButton(
                iconSize: 40,
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: audioHandler.skipToNext,
              ),
              StreamBuilder<LoopMode>(
                stream: audioHandler.loopStream,
                builder: (context, snap) {
                  final mode = snap.data ?? LoopMode.off;
                  return IconButton(
                    tooltip: 'تكرار',
                    icon: Icon(
                      mode == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                      color: mode == LoopMode.off
                          ? null
                          : Theme.of(context).colorScheme.primary,
                    ),
                    onPressed: audioHandler.cycleLoop,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Large cover on the now-playing screen.
class _BigArt extends StatelessWidget {
  const _BigArt({required this.songId});

  final Object? songId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.of(context).size.width - 48;
    final side = width > 380 ? 380.0 : width;
    final placeholder = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Icon(Icons.music_note_rounded, size: side / 3, color: scheme.primary),
    );
    if (songId is! int) return placeholder;
    return SizedBox(
      width: side,
      height: side,
      child: QueryArtworkWidget(
        id: songId as int,
        type: ArtworkType.AUDIO,
        size: 1000,
        quality: 100,
        artworkWidth: side,
        artworkHeight: side,
        artworkFit: BoxFit.cover,
        artworkBorder: BorderRadius.circular(32),
        nullArtworkWidget: placeholder,
      ),
    );
  }
}
