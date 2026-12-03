import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/breadcrumb.dart';
import '../data/database.dart';
import '../data/queries.dart';

/// Plays local files and exposes them to the notification, the lock screen
/// and headset buttons through audio_service. Also counts plays.
class MusicHandler extends BaseAudioHandler with SeekHandler {
  MusicHandler(this._db) {
    _init();
  }

  final AppDatabase _db;
  final AudioPlayer _player = AudioPlayer();

  // Play counting: a play counts after the song was really listened to for
  // 30 seconds, or half of it if it is shorter than a minute.
  Duration _listened = Duration.zero;
  Duration? _lastPosition;
  bool _counted = false;

  Stream<bool> get shuffleStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopStream => _player.loopModeStream;

  Future<void> _init() async {
    await _player.setVolume(1.0);
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    _player.playbackEventStream.listen(
      (event) => playbackState.add(_stateFrom(event)),
      onError: (Object e, StackTrace s) {},
    );
    _player.currentIndexStream.listen((index) {
      _listened = Duration.zero;
      _lastPosition = null;
      _counted = false;
      final items = queue.value;
      if (index != null && index >= 0 && index < items.length) {
        mediaItem.add(items[index]);
      }
    });
    _player.positionStream.listen(_countPlay);
    // Queue ended: pause and go back to the start.
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _player.pause();
        _player.seek(Duration.zero, index: 0);
      }
    });
  }

  void _countPlay(Duration position) {
    final last = _lastPosition;
    _lastPosition = position;
    if (!_player.playing) return;
    if (last != null) {
      final delta = position - last;
      if (delta > Duration.zero && delta < const Duration(milliseconds: 1500)) {
        _listened += delta;
      } else if (_counted && position < const Duration(seconds: 2)) {
        // Song started over (repeat one): allow another count.
        _listened = Duration.zero;
        _counted = false;
      }
    }
    if (_counted) return;
    final item = mediaItem.value;
    if (item == null) return;
    final total = item.duration ?? Duration.zero;
    var threshold = const Duration(seconds: 30);
    if (total > Duration.zero && total < const Duration(seconds: 60)) {
      threshold = total ~/ 2;
    }
    if (_listened >= threshold) {
      _counted = true;
      final songId = item.extras?['songId'];
      if (songId is int) {
        _db.recordPlay(songId).catchError((Object _) {});
      }
    }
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

  AudioSource _sourceFor(Song s) => AudioSource.uri(Uri.file(s.path), tag: s.id);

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
      songs.map(_sourceFor).toList(),
      initialIndex: startIndex,
      initialPosition: Duration.zero,
    );
    Breadcrumb.mark('play-loaded');
    mediaItem.add(items[startIndex]);
    await _player.play();
    Breadcrumb.mark('play-done');
  }

  /// Puts [song] right after the current one.
  Future<void> playNext(Song song) async {
    if (queue.value.isEmpty) return playQueue([song], 0);
    final at = (_player.currentIndex ?? -1) + 1;
    final items = [...queue.value]..insert(at, _itemFor(song));
    queue.add(items);
    await _player.insertAudioSource(at, _sourceFor(song));
  }

  /// Adds [song] at the end of the queue.
  Future<void> addToQueue(Song song) async {
    if (queue.value.isEmpty) return playQueue([song], 0);
    queue.add([...queue.value, _itemFor(song)]);
    await _player.addAudioSource(_sourceFor(song));
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    final items = [...queue.value]..removeAt(index);
    queue.add(items);
    await _player.removeAudioSourceAt(index);
    if (items.isEmpty) mediaItem.add(null);
  }

  Future<void> toggleShuffle() async {
    final on = !_player.shuffleModeEnabled;
    if (on) await _player.shuffle();
    await _player.setShuffleModeEnabled(on);
  }

  /// Off, then repeat all, then repeat one.
  Future<void> cycleLoop() async {
    final next = switch (_player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await _player.setLoopMode(next);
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
