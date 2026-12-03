import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/breadcrumb.dart';
import '../data/database.dart';

/// Plays local files and exposes them to the notification, the lock screen
/// and headset buttons through audio_service.
class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler() {
    _init();
  }

  final AudioPlayer _player = AudioPlayer();

  Future<void> _init() async {
    await _player.setVolume(1.0);
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Player state to the system playback state.
    _player.playbackEventStream.listen(
      (event) => playbackState.add(_stateFrom(event)),
      onError: (Object e, StackTrace s) {},
    );
    // Current item follows the player's current index.
    _player.currentIndexStream.listen((index) {
      final items = queue.value;
      if (index != null && index >= 0 && index < items.length) {
        mediaItem.add(items[index]);
      }
    });
    // Queue ended: stop at the end instead of leaving a stuck state.
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _player.pause();
        _player.seek(Duration.zero, index: 0);
      }
    });
  }

  PlaybackState _stateFrom(PlaybackEvent event) {
    final playing = _player.playing;
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex,
    );
  }

  MediaItem _itemFor(Song s) => MediaItem(
        id: s.id.toString(),
        title: s.title,
        artist: s.artist.isEmpty ? null : s.artist,
        album: s.album.isEmpty ? null : s.album,
        duration: Duration(milliseconds: s.durationMs),
        extras: {'songId': s.id, 'path': s.path},
      );

  /// Replaces the queue with [songs] and starts playing at [startIndex].
  Future<void> playQueue(List<Song> songs, int startIndex) async {
    if (songs.isEmpty) return;
    Breadcrumb.mark('play-begin');
    // Android 13+ shows no notification without this permission.
    if (!await Permission.notification.isGranted) {
      await Permission.notification.request();
    }
    final items = songs.map(_itemFor).toList();
    queue.add(items);
    await _player.setAudioSources(
      [
        for (final s in songs) AudioSource.uri(Uri.file(s.path), tag: s.id),
      ],
      initialIndex: startIndex,
      initialPosition: Duration.zero,
    );
    Breadcrumb.mark('play-loaded');
    mediaItem.add(items[startIndex]);
    await _player.play();
    Breadcrumb.mark('play-done');
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.seekToNext();

  @override
  Future<void> skipToPrevious() async {
    // Within the first 3 seconds go to the previous song, later restart.
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    await _player.seek(Duration.zero, index: index);
    await _player.play();
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }
}
