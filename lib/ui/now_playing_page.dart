import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'package:flutter/material.dart';

import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import 'songs_tab.dart' show SongList;
import 'playlist_sheet.dart';
import 'settings_page.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_picker_page.dart';
import 'song_tile.dart' show withAudio, showMessage, formatDuration;
import 'lyrics_page.dart';
import 'queue_page.dart';
import 'trim_page.dart';

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key});

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  bool _lyricsView = false;
  bool _volume = false;
  String? _drillTitle;
  List<Song>? _drillSongs;

  Future<Song?> _current() async {
    final id = audioHandler.mediaItem.value?.extras?['songId'];
    if (id is! int) return null;
    final songs = await db.songsByIds([id]);
    return songs.isEmpty ? null : songs.first;
  }

  Future<void> _openLyrics() async {
    final song = await _current();
    if (song == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => LyricsPage(song: song)),
    );
  }

  Future<void> _trim() async {
    final song = await _current();
    if (song == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TrimPage(song: song)),
    );
  }

  Future<void> _toggleLyrics(int? songId) async {
    if (_lyricsView) {
      setState(() => _lyricsView = false);
      return;
    }
    if (songId == null) return;
    final l = await db.getLyrics(songId);
    if (!mounted) return;
    if (l == null || l.plain.trim().isEmpty) {
      showMessage(context, tr('مفيش كلمات محفوظة للأغنية دي. افتحها من القائمة > الكلمات'));
      return;
    }
    setState(() => _lyricsView = true);
  }

  Future<void> _addNext() async {
    final song = await Navigator.of(context).push<Song>(
      MaterialPageRoute<Song>(builder: (_) => SongPickerPage()),
    );
    if (song == null || !mounted) return;
    await withAudio(context, () => audioHandler.playNext(song));
    if (mounted) showMessage(context, tr('هتشتغل "${song.title}" بعد الأغنية دي'));
  }

  Future<void> _sleep() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in [15, 30, 45, 60, 90])
              ListTile(
                leading: Icon(Icons.bedtime_outlined),
                title: Text(tr('بعد $m دقيقة')),
                onTap: () => Navigator.pop(c, m),
              ),
            ListTile(
              leading: Icon(Icons.edit_outlined),
              title: Text(tr('مدة مخصصة')),
              onTap: () => Navigator.pop(c, -1),
            ),
            if (audioHandler.sleepUntil.value != null)
              ListTile(
                leading: Icon(Icons.timer_off_outlined),
                title: Text(tr('إلغاء مؤقت النوم')),
                onTap: () => Navigator.pop(c, 0),
              ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    if (choice == -1) {
      if (!mounted) return;
      final ctrl = TextEditingController();
      final typed = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('مؤقت النوم بالدقايق')),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(hintText: tr('عدد الدقايق')),
            onSubmitted: (v) => Navigator.pop(c, int.tryParse(v.trim())),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('إلغاء'))),
            FilledButton(
              onPressed: () => Navigator.pop(c, int.tryParse(ctrl.text.trim())),
              child: Text(tr('تأكيد')),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (typed == null || typed <= 0) return;
      audioHandler.setSleepTimer(Duration(minutes: typed));
      if (mounted) showMessage(context, tr('الموسيقى هتقف بعد $typed دقيقة'));
      return;
    }
    audioHandler.setSleepTimer(choice == 0 ? null : Duration(minutes: choice));
    if (mounted) {
      showMessage(
        context,
        choice == 0 ? tr('اتلغى مؤقت النوم') : tr('الموسيقى هتقف بعد $choice دقيقة'),
      );
    }
  }

  Future<void> _details() async {
    final song = await _current();
    if (song == null || !mounted) return;
    String row(String k, String v) => '$k: $v';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('تفاصيل الأغنية')),
        content: SelectableText(
          [
            row(tr('الاسم'), song.title),
            row(tr('الفنان'), song.artist.isEmpty ? '-' : song.artist),
            row(tr('الألبوم'), song.album.isEmpty ? '-' : song.album),
            row(tr('المدة'), formatDuration(song.durationMs)),
            row(tr('المجلد'), song.folder),
            row(tr('الملف'), song.path),
          ].join('\n\n'),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('تمام')))],
      ),
    );
  }

  Future<void> _group({required bool album}) async {
    final song = await _current();
    if (song == null || !mounted) return;
    final all = await db.watchAllSongs().first;
    final name = album ? song.album : song.artist;
    final list = all.where((s) => (album ? s.album : s.artist) == name).toList();
    if (!mounted || list.isEmpty) return;
    setState(() {
      _drillTitle = name.isEmpty ? '-' : name;
      _drillSongs = list;
      _lyricsView = false;
    });
  }

  void _menu(String v) {
    switch (v) {
      case 'details':
        _details();
      case 'album':
        _group(album: true);
      case 'artist':
        _group(album: false);
      case 'lyrics':
        _openLyrics();
      case 'trim':
        _trim();
      case 'sleep':
        _sleep();
      case 'next':
        _addNext();
      case 'settings':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: '/settings'),
            builder: (_) => SettingsPage(),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 400) Navigator.of(context).maybePop();
      },
      child: Scaffold(
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface,
                Color.alphaBlend(scheme.primary.withValues(alpha: 0.28), scheme.surface),
              ],
            ),
          ),
          child: SafeArea(
            child: StreamBuilder<MediaItem?>(
              stream: audioHandler.mediaItem,
              builder: (context, snap) {
                final item = snap.data;
                final songId = item?.extras?['songId'] is int
                    ? item!.extras!['songId'] as int
                    : null;
                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: tr('تصغير'),
                            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          Spacer(),
                          IconButton(
                            tooltip: tr('الصوت'),
                            icon: Icon(
                              _volume ? Icons.volume_up_rounded : Icons.volume_up_outlined,
                            ),
                            onPressed: () => setState(() => _volume = !_volume),
                          ),
                          PopupMenuButton<String>(
                            onSelected: _menu,
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'details', child: Text(tr('تفاصيل الأغنية'))),
                              PopupMenuItem(value: 'album', child: Text(tr('الألبوم'))),
                              PopupMenuItem(value: 'artist', child: Text(tr('الفنان'))),
                              PopupMenuItem(value: 'lyrics', child: Text(tr('الكلمات'))),
                              PopupMenuItem(value: 'trim', child: Text(tr('قص ونغمة'))),
                              PopupMenuItem(value: 'next', child: Text(tr('شغّل أغنية بعد دي'))),
                              PopupMenuItem(value: 'sleep', child: Text(tr('مؤقت النوم'))),
                              PopupMenuItem(value: 'settings', child: Text(tr('الإعدادات'))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: item == null
                          ? Center(child: Text(tr('مفيش حاجة شغالة')))
                          : _body(context, item, songId),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, MediaItem item, int? songId) {
    final scheme = Theme.of(context).colorScheme;
    final lyricsOn = _lyricsView && songId != null && _drillSongs == null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _drillSongs != null
                      ? Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  icon: Icon(Icons.close_rounded),
                                  onPressed: () => setState(() {
                                    _drillSongs = null;
                                    _drillTitle = null;
                                  }),
                                ),
                                Expanded(
                                  child: Text(
                                    _drillTitle ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                            Expanded(child: SongList(songs: _drillSongs!)),
                          ],
                        )
                      : _lyricsView && songId != null
                      ? _LyricsFace(songId: songId, onTap: () => _toggleLyrics(songId))
                      : GestureDetector(
                          onTap: () => _toggleLyrics(songId),
                          child: Center(child: _BigArt(songId: item.extras?['songId'])),
                        ),
                ),
                if (_volume)
                  PositionedDirectional(
                    end: 0,
                    top: 40,
                    child: Container(
                      width: 52,
                      height: 220,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: StreamBuilder<double>(
                        stream: audioHandler.volumeStream,
                        initialData: audioHandler.volume,
                        builder: (context, v) => RotatedBox(
                          quarterTurns: 3,
                          child: Slider(
                            value: (v.data ?? 1).clamp(0.0, 1.0),
                            onChanged: audioHandler.setVolume,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!lyricsOn) ...[
          SizedBox(height: 16),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 6),
          Text(
            item.artist ?? tr('فنان غير معروف'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
          ),
          Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: tr('قائمة الانتظار'),
                icon: Icon(Icons.queue_music_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => QueuePage()),
                ),
              ),
              ValueListenableBuilder<Set<int>>(
                valueListenable: AppSettings.favorites,
                builder: (context, favs, _) {
                  final on = songId != null && favs.contains(songId);
                  return IconButton(
                    tooltip: tr('المفضلة'),
                    icon: Icon(
                      on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      color: on ? Colors.redAccent : null,
                    ),
                    onPressed: songId == null ? null : () => AppSettings.toggleFavorite(songId),
                  );
                },
              ),
              IconButton(
                tooltip: tr('إضافة لقائمة تشغيل'),
                icon: Icon(Icons.add_rounded, size: 28),
                onPressed: songId == null
                    ? null
                    : () => showAddToPlaylistSheet(context, [songId]),
              ),
            ],
          ),
          ],
          _SeekBar(duration: item.duration ?? Duration.zero),
          SizedBox(height: 4),
          _Controls(),
          SizedBox(height: 20),
        ],
      ),
    );
  }
}

/// Lyrics in place of the cover: centred, text size adjustable and remembered.
class _LyricsFace extends StatelessWidget {
  const _LyricsFace({required this.songId, required this.onTap});

  final int songId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Lyric?>(
      future: db.getLyrics(songId),
      builder: (context, snap) {
        final text = snap.data?.plain ?? '';
        return Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: tr('تصغير الخط'),
                  icon: Icon(Icons.text_decrease_rounded),
                  onPressed: () => AppSettings.setLyricsFontSize(
                    AppSettings.lyricsFontSize.value - 2,
                  ),
                ),
                IconButton(
                  tooltip: tr('تكبير الخط'),
                  icon: Icon(Icons.text_increase_rounded),
                  onPressed: () => AppSettings.setLyricsFontSize(
                    AppSettings.lyricsFontSize.value + 2,
                  ),
                ),
              ],
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Center(
                  child: SingleChildScrollView(
                    child: ValueListenableBuilder<double>(
                      valueListenable: AppSettings.lyricsFontSize,
                      builder: (context, size, _) => Text(
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: size, height: 1.8, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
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
                  tooltip: tr('عشوائي'),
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
                icon: Icon(Icons.skip_previous_rounded),
                onPressed: audioHandler.skipToPrevious,
              ),
              SizedBox(width: 16),
              IconButton(
                iconSize: 64,
                icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: playing ? audioHandler.pause : audioHandler.play,
              ),
              SizedBox(width: 16),
              IconButton(
                iconSize: 40,
                icon: Icon(Icons.skip_next_rounded),
                onPressed: audioHandler.skipToNext,
              ),
              StreamBuilder<LoopMode>(
                stream: audioHandler.loopStream,
                builder: (context, snap) {
                  final mode = snap.data ?? LoopMode.off;
                  return IconButton(
                    tooltip: tr('تكرار'),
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
    final side = width > 400 ? 400.0 : width;
    final placeholder = Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(36),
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
        artworkBorder: BorderRadius.circular(36),
        nullArtworkWidget: placeholder,
      ),
    );
  }
}
