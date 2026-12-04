import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/breadcrumb.dart';
import '../core/messages.dart';
import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';

/// The song playing right now, with the folder, album and artist it belongs
/// to, so any list can mark the row that holds it.
class NowPlaying {
  const NowPlaying(this.id, this.folder, this.album, this.artist);

  final int? id;
  final String folder;
  final String album;
  final String artist;

  bool inFolder(String path) =>
      path.isNotEmpty && (folder == path || folder.startsWith('$path/'));

  bool inAlbum(String name) => name.isNotEmpty && album == name;

  bool inArtist(String name) => name.isNotEmpty && artist == name;
}

/// Updated by the handler whenever the playing item changes.
final ValueNotifier<NowPlaying?> playingNow = ValueNotifier<NowPlaying?>(null);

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

  /// When the sleep timer will pause playback, or null.
  final ValueNotifier<DateTime?> sleepUntil = ValueNotifier<DateTime?>(null);
  Timer? _sleepTimer;
  Timer? _saveTimer;
  bool _restoring = false;

  Stream<bool> get shuffleStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopStream => _player.loopModeStream;
  Stream<double> get volumeStream => _player.volumeStream;
  Stream<double> get speedStream => _player.speedStream;
  double get speed => _player.speed;
  double get volume => _player.volume;
  Future<void> setVolume(double v) => _player.setVolume(v.clamp(0.0, 1.0));
  Future<void> setSpeed(double v) => _player.setSpeed(v.clamp(0.5, 2.0));
  bool get skipSilence => _player.skipSilenceEnabled;
  Future<void> setSkipSilence(bool on) => _player.setSkipSilenceEnabled(on);

  Future<void> _init() async {
    await _player.setVolume(1.0);
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    _player.playbackEventStream.listen(
      (event) => playbackState.add(_stateFrom(event)),
      onError: (Object e, StackTrace s) =>
          showGlobalMessage('خطأ في التشغيل: $e'),
    );
    _player.playerStateStream.listen((_) {}, onError: (Object e, StackTrace s) {
      showGlobalMessage('خطأ في التشغيل: $e');
    });
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_player.playing) _saveResume();
    });
    _player.playingStream.listen((playing) {
      if (!playing) _saveResume();
    });
    _player.currentIndexStream.listen((index) {
      _saveResume();
      _listened = Duration.zero;
      _lastPosition = null;
      _counted = false;
      final items = queue.value;
      if (index != null && index >= 0 && index < items.length) {
        mediaItem.add(items[index]);
      }
    });
    _player.positionStream.listen(_countPlay);
    // Every list reads this to shade the row that holds the current song.
    mediaItem.listen((m) => playingNow.value = _nowPlaying(m));
    // Queue ended: pause and go back to the start.
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _player.pause();
        _player.seek(Duration.zero, index: 0);
      }
    });
  }

  /// Remembers the queue and position so the app can pick up where it left.
  void _saveResume() {
    try {
      final prefs = AppSettings.prefs;
      final items = queue.value;
      if (_restoring || prefs == null || items.isEmpty) return;
      final ids = [
        for (final i in items)
          if (i.extras?['songId'] is int) '${i.extras!['songId']}',
      ];
      if (ids.length != items.length) return;
      prefs.setStringList('resumeIds', ids);
      prefs.setInt('resumeIndex', _player.currentIndex ?? 0);
      prefs.setInt('resumePosMs', _player.position.inMilliseconds);
    } catch (_) {}
  }

  /// Loads the last queue, paused, at the saved position. Does nothing when
  /// something is already loaded.
  Future<void> restoreLast() async {
    _restoring = true;
    try {
      final prefs = AppSettings.prefs;
      if (prefs == null || queue.value.isNotEmpty) return;
      final ids = (prefs.getStringList('resumeIds') ?? const <String>[])
          .map(int.tryParse)
          .whereType<int>()
          .toList();
      if (ids.isEmpty) return;
      final index = prefs.getInt('resumeIndex') ?? 0;
      final pos = prefs.getInt('resumePosMs') ?? 0;
      final currentId = index >= 0 && index < ids.length ? ids[index] : null;
      final songs = (await _db.songsByIds(ids))
          .where((s) => File(s.path).existsSync())
          .toList();
      if (songs.isEmpty) return;
      var start = songs.indexWhere((s) => s.id == currentId);
      var position = Duration(milliseconds: pos);
      if (start < 0) {
        start = 0;
        position = Duration.zero;
      }
      final items = songs.map(_itemFor).toList();
      queue.add(items);
      await _step(
        'استرجاع آخر قائمة',
        _player.setAudioSources(
          songs.map(_sourceFor).toList(),
          initialIndex: start,
          initialPosition: position,
          preload: false,
        ),
        20,
      );
      mediaItem.add(items[start]);
    } catch (_) {
      // Resume is a convenience, never an error.
    } finally {
      await Future<void>.delayed(const Duration(seconds: 1));
      _restoring = false;
    }
  }

  /// Pauses playback after [d]. Null cancels.
  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    if (d == null) {
      sleepUntil.value = null;
      return;
    }
    sleepUntil.value = DateTime.now().add(d);
    _sleepTimer = Timer(d, () {
      _player.pause();
      sleepUntil.value = null;
    });
  }

  Future<void> moveInQueue(int from, int to) async {
    final items = [...queue.value];
    if (from < 0 || from >= items.length || to < 0 || to >= items.length) return;
    final it = items.removeAt(from);
    items.insert(to, it);
    queue.add(items);
    await _player.moveAudioSource(from, to);
    _saveResume();
  }

  /// Reorders the queue by [by] (title, artist, album, added, duration),
  /// keeping the song that is playing right where it belongs in the new order.
  /// The swap is one step: the list changes once and the player is reloaded at
  /// the same place, so nothing reshuffles on screen and the audio does not
  /// stutter through a move per row.
  Future<void> sortQueue(String by) async {
    final items = [...queue.value];
    if (items.length < 2) return;
    int addedOf(MediaItem m) {
      final v = m.extras?['added'];
      return v is int ? v : 0;
    }

    int cmp(MediaItem a, MediaItem b) {
      switch (by) {
        case 'artist':
          return (a.artist ?? '').toLowerCase().compareTo((b.artist ?? '').toLowerCase());
        case 'album':
          return (a.album ?? '').toLowerCase().compareTo((b.album ?? '').toLowerCase());
        case 'added':
          return addedOf(b).compareTo(addedOf(a));
        case 'duration':
          return (a.duration ?? Duration.zero).compareTo(b.duration ?? Duration.zero);
        default:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    }

    final order = List<int>.generate(items.length, (i) => i)
      ..sort((x, y) => cmp(items[x], items[y]));
    var moved = false;
    for (var i = 0; i < order.length; i++) {
      if (order[i] != i) {
        moved = true;
        break;
      }
    }
    if (!moved) return;
    final current = _player.currentIndex;
    final newIndex = current == null ? -1 : order.indexOf(current);
    final position = _player.position;
    queue.add([for (final i in order) items[i]]);
    if (newIndex >= 0) {
      try {
        await _player.setAudioSources(
          [for (final i in order) _sourceOf(items[i])],
          initialIndex: newIndex,
          initialPosition: position,
          preload: true,
        );
      } catch (_) {
        // The player was reloading anyway: the new order is already in queue.
      }
    }
    _saveResume();
  }

  /// The audio source for an item already in the queue, so the queue can be
  /// rebuilt in a new order without going back to the database.
  AudioSource _sourceOf(MediaItem m) {
    final path = m.extras?['path'];
    final tag = int.tryParse(m.id);
    if (path is String && path.isNotEmpty) {
      return AudioSource.uri(Uri.file(path), tag: tag);
    }
    return AudioSource.uri(Uri.parse(m.id), tag: tag);
  }

  Future<void> clearQueue() async {
    await _player.stop();
    await _player.clearAudioSources();
    queue.add(<MediaItem>[]);
    mediaItem.add(null);
    AppSettings.prefs?.remove('resumeIds');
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

  NowPlaying _nowPlaying(MediaItem? m) {
    final id = m?.extras?['songId'];
    final path = m?.extras?['path'];
    var folder = '';
    if (path is String) {
      final i = path.lastIndexOf('/');
      if (i > 0) folder = path.substring(0, i);
    }
    return NowPlaying(id is int ? id : null, folder, m?.album ?? '', m?.artist ?? '');
  }

  MediaItem _itemFor(Song s) => MediaItem(
        id: s.id.toString(),
        title: s.title,
        artist: s.artist.isEmpty ? null : s.artist,
        album: s.album.isEmpty ? null : s.album,
        duration: Duration(milliseconds: s.durationMs),
        extras: {'songId': s.id, 'path': s.path, 'added': s.dateAddedSec},
      );

  AudioSource _sourceFor(Song s) => AudioSource.uri(Uri.file(s.path), tag: s.id);

  /// Runs one playback step with a time limit. A hang becomes a message that
  /// names the step instead of silence.
  Future<T> _step<T>(String name, Future<T> work, int seconds) async {
    Breadcrumb.mark('play-$name');
    try {
      return await work.timeout(Duration(seconds: seconds));
    } on TimeoutException {
      throw 'تعطلت خطوة "$name" أكتر من $seconds ثانية';
    }
  }

  /// Replaces the queue with [songs] and starts playing at [startIndex].
  Future<void> playQueue(List<Song> songs, int startIndex) async {
    if (songs.isEmpty) return;
    Breadcrumb.mark('play-begin');
    // Android 13+ shows no notification without this permission. Asked in the
    // background so a dialog can never block playback.
    if (!await Permission.notification.isGranted) {
      unawaited(Permission.notification.request());
    }
    final items = songs.map(_itemFor).toList();
    queue.add(items);
    final song = songs[startIndex];
    if (!File(song.path).existsSync()) {
      throw 'ملف الأغنية مش موجود: ${song.path}';
    }
    await _step(
      'تحميل الأغنية',
      _player.setAudioSources(
        songs.map(_sourceFor).toList(),
        initialIndex: startIndex,
        initialPosition: Duration.zero,
        preload: true,
      ),
      20,
    );
    mediaItem.add(items[startIndex]);
    Breadcrumb.mark('play-start');
    // play() finishes only when playback ends, so it is not awaited.
    unawaited(
      _player.play().catchError((Object e) {
        showGlobalMessage('تعذر التشغيل: $e');
      }),
    );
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
