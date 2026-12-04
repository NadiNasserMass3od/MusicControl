import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'package:flutter/material.dart';

import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/audio_tools.dart';
import '../core/messages.dart' show navKey;
import '../core/settings.dart';
import '../data/lyrics_service.dart' show LrcLine, parseLrc;
import '../data/database.dart';
import 'playlist_sheet.dart';
import 'settings_page.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_picker_page.dart';
import 'song_tile.dart' show withAudio, showMessage, formatDuration;
import 'library_tabs.dart' show GroupPage;
import 'lyrics_page.dart';
import 'queue_page.dart';
import 'trim_page.dart';

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// True while the player screen is on the navigator, so a second tap on the
/// pill cannot stack a second one.
bool playerOpen = false;

/// Opens the player. [from] is where the cover sits on screen now (the mini
/// player's cover), so the big cover can grow out of it.
void openPlayer(BuildContext context, {Rect? from}) {
  if (playerOpen) return;
  navKey.currentState?.push(PlayerRoute(from: from));
}

/// The player slides in over a short fade: the cover grows out of the mini
/// player while the rest of the page fades up behind it. Back or a swipe down
/// plays the same thing in reverse.
class PlayerRoute extends PageRouteBuilder<void> {
  PlayerRoute({Rect? from})
      : super(
          settings: const RouteSettings(name: '/now'),
          transitionDuration: const Duration(milliseconds: 340),
          reverseTransitionDuration: const Duration(milliseconds: 280),
          opaque: true,
          pageBuilder: (_, animation, __) => NowPlayingPage(animation: animation, from: from),
        );
}

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key, required this.animation, this.from});

  final Animation<double> animation;
  final Rect? from;

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  bool _lyricsView = false;

  @override
  void initState() {
    super.initState();
    playerOpen = true;
  }

  @override
  void dispose() {
    playerOpen = false;
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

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
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: album ? '/player/album' : '/player/artist'),
        builder: (_) => GroupPage(
          title: name.isEmpty ? tr('غير معروف') : name,
          songs: list,
        ),
      ),
    );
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
    return Material(
      type: MaterialType.transparency,
      child: StreamBuilder<MediaItem?>(
        stream: audioHandler.mediaItem,
        builder: (context, snap) {
          final item = snap.data;
          final raw = item?.extras?['songId'];
          final songId = raw is int ? raw : null;
          return AnimatedBuilder(
            animation: widget.animation,
            builder: (context, _) => _page(context, widget.animation.value, item, songId),
          );
        },
      ),
    );
  }

  static double _span(double t, double from, double to) =>
      Curves.easeOut.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  Widget _at(Rect r, Widget child) => Positioned(
        left: r.left,
        top: r.top,
        width: r.width,
        height: r.height,
        child: child,
      );

  Widget _page(BuildContext context, double t, MediaItem? item, int? songId) {
    final scheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    final geo = _Geo(size: mq.size, pad: mq.padding);
    final lyricsOn = _lyricsView && songId != null;
    final eased = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    final rest = _span(t, 0.30, 1.0);
    final from = widget.from ?? Rect.fromLTWH(24, mq.size.height - 100, 44, 44);
    final lyricsRect = Rect.fromLTRB(12, geo.header.bottom + 4, w - 12, geo.actions.top - 4);
    final artRect = Rect.lerp(from, geo.art, eased)!;
    final radius = 12 + 12 * eased;

    Widget fade(Widget child) => Opacity(
          opacity: rest,
          child: Transform.translate(offset: Offset(0, (1 - rest) * 28), child: child),
        );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Swipe down closes. The lyrics scroll, so there the swipe only counts
      // on the top bar.
      onVerticalDragEnd: lyricsOn
          ? null
          : (d) {
              if ((d.primaryVelocity ?? 0) > 700) _close();
            },
      child: Stack(
        children: [
          Positioned.fill(
            child: Opacity(
              opacity: eased,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      scheme.surface,
                      Color.alphaBlend(scheme.primary.withValues(alpha: 0.22), scheme.surface),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (item == null)
            Center(child: Text(tr('مفيش حاجة شغالة')))
          else ...[
            if (lyricsOn)
              _at(
                lyricsRect,
                Opacity(
                  opacity: rest,
                  child: _LyricsFace(
                    songId: songId!,
                    onTap: () => _toggleLyrics(songId),
                  ),
                ),
              )
            else
              _at(
                artRect,
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: songId == null ? null : () => _toggleLyrics(songId),
                  child: _artFace(context, songId, radius),
                ),
              ),
            if (!lyricsOn) ...[
              _at(
                geo.title,
                fade(Align(
                  alignment: Alignment.center,
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                )),
              ),
              _at(
                geo.artist,
                fade(Align(
                  alignment: Alignment.center,
                  child: Text(
                    item.artist ?? tr('فنان غير معروف'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
                  ),
                )),
              ),
              _at(geo.heart, fade(_heart(songId))),
              _at(geo.add, fade(_add(songId))),
              _at(geo.queueAction, fade(_icon(Icons.queue_music_rounded, 26, _openQueue))),
            ],
            _at(geo.seek, fade(_SeekBar(duration: item.duration ?? Duration.zero))),
            _at(geo.shuffle, fade(_shuffle(context))),
            _at(geo.prev, fade(_icon(Icons.skip_previous_rounded, 38, audioHandler.skipToPrevious))),
            _at(geo.play, fade(_play(context, 1))),
            _at(geo.next, fade(_icon(Icons.skip_next_rounded, 38, audioHandler.skipToNext))),
            _at(geo.repeat, fade(_repeat(context))),
            _at(geo.header, fade(_headerRow(context, item, lyricsOn))),
          ],
        ],
      ),
    );
  }

  void _openQueue() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/queue'),
        builder: (_) => QueuePage(),
      ),
    );
  }

  Widget _headerRow(BuildContext context, MediaItem item, bool lyricsOn) {
    return Row(
      children: [
        IconButton(
          tooltip: tr('تصغير'),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          onPressed: _close,
        ),
        if (lyricsOn)
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                Text(
                  item.artist ?? tr('فنان غير معروف'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else
          const Spacer(),
        IconButton(
          tooltip: tr('الصوت'),
          icon: const Icon(Icons.volume_up_outlined),
          onPressed: () => AudioTools.showVolumePanel(),
        ),
        PopupMenuButton<String>(
          tooltip: tr('المزيد'),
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
    );
  }

  Widget _icon(IconData icon, double size, VoidCallback? onTap, {Color? color}) {
    return Center(
      child: IconButton(
        icon: Icon(icon, size: size),
        color: color,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: size + 14, height: size + 14),
        onPressed: onTap,
      ),
    );
  }

  Widget _play(BuildContext context, double t) {
    final scheme = Theme.of(context).colorScheme;
    return StreamBuilder<PlaybackState>(
      stream: audioHandler.playbackState,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        final d = 40 + 28 * t;
        return Center(
          child: Container(
            width: d,
            height: d,
            decoration: BoxDecoration(
              color: Color.lerp(Colors.transparent, scheme.primary, t),
              shape: BoxShape.circle,
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: playing ? audioHandler.pause : audioHandler.play,
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 30 + 10 * t,
                color: Color.lerp(scheme.onSurface, scheme.onPrimary, t),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _shuffle(BuildContext context) {
    return StreamBuilder<bool>(
      stream: audioHandler.shuffleStream,
      builder: (context, snap) => _icon(
        Icons.shuffle_rounded,
        24,
        audioHandler.toggleShuffle,
        color: (snap.data ?? false) ? Theme.of(context).colorScheme.primary : null,
      ),
    );
  }

  Widget _repeat(BuildContext context) {
    return StreamBuilder<LoopMode>(
      stream: audioHandler.loopStream,
      builder: (context, snap) {
        final mode = snap.data ?? LoopMode.off;
        return _icon(
          mode == LoopMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          24,
          audioHandler.cycleLoop,
          color: mode == LoopMode.off ? null : Theme.of(context).colorScheme.primary,
        );
      },
    );
  }

  Widget _heart(int? songId) {
    return ValueListenableBuilder<Set<int>>(
      valueListenable: AppSettings.favorites,
      builder: (context, favs, _) {
        final on = songId != null && favs.contains(songId);
        return _icon(
          on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          26,
          songId == null ? null : () => AppSettings.toggleFavorite(songId),
          color: on ? Colors.redAccent : null,
        );
      },
    );
  }

  Widget _add(int? songId) {
    return _icon(
      Icons.playlist_add_rounded,
      28,
      songId == null ? null : () => showAddToPlaylistSheet(context, [songId]),
    );
  }

  /// The cover, filling whatever rectangle it is given.
  Widget _artFace(BuildContext context, int? songId, double radius) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final r = BorderRadius.circular(radius);
        final placeholder = Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: r,
          ),
          child: Icon(
            Icons.music_note_rounded,
            size: c.maxWidth / 3,
            color: scheme.primary,
          ),
        );
        if (songId == null) return placeholder;
        return QueryArtworkWidget(
          id: songId,
          type: ArtworkType.AUDIO,
          size: 1000,
          quality: 100,
          artworkWidth: c.maxWidth,
          artworkHeight: c.maxHeight,
          artworkFit: BoxFit.cover,
          artworkBorder: r,
          nullArtworkWidget: placeholder,
        );
      },
    );
  }
}

/// Where every piece of the player sits, and where the morph takes it from.
class _Geo {
  _Geo({required this.size, required this.pad}) {
    final fixed = pad.top + pad.bottom + 352;
    var s = size.width - 48;
    if (s > 380) s = 380;
    final room = size.height - fixed;
    if (s > room) s = room;
    if (s < 120) s = 120;
    artS = s;
  }

  final Size size;
  final EdgeInsets pad;
  late final double artS;

  double get w => size.width;

  Rect get art => Rect.fromLTWH((w - artS) / 2, pad.top + 64, artS, artS);
  Rect get title => Rect.fromLTWH(24, art.bottom + 18, w - 48, 34);
  Rect get artist => Rect.fromLTWH(24, title.bottom + 2, w - 48, 22);
  Rect get actions => Rect.fromLTWH(16, artist.bottom + 10, w - 32, 44);
  Rect get seek => Rect.fromLTWH(20, actions.bottom + 6, w - 40, 54);
  Rect get controls => Rect.fromLTWH(0, seek.bottom + 6, w, 76);
  Rect get header => Rect.fromLTWH(8, pad.top + 2, w - 16, 52);

  double get controlY => controls.center.dy;

  Rect get queueAction => Rect.fromCenter(
      center: Offset(actions.right - 22, actions.center.dy), width: 48, height: 48);
  Rect get heart =>
      Rect.fromCenter(center: Offset(w / 2, actions.center.dy), width: 48, height: 48);
  Rect get add =>
      Rect.fromCenter(center: Offset(actions.left + 22, actions.center.dy), width: 48, height: 48);

  Rect get shuffle =>
      Rect.fromCenter(center: Offset(w / 2 - 148, controlY), width: 48, height: 48);
  Rect get prev =>
      Rect.fromCenter(center: Offset(w / 2 - 92, controlY), width: 48, height: 48);
  Rect get play => Rect.fromCenter(center: Offset(w / 2, controlY), width: 68, height: 68);
  Rect get next =>
      Rect.fromCenter(center: Offset(w / 2 + 92, controlY), width: 48, height: 48);
  Rect get repeat =>
      Rect.fromCenter(center: Offset(w / 2 + 148, controlY), width: 48, height: 48);

}

/// Lyrics in place of the cover. Synced lyrics follow playback line by line;
/// plain lyrics say so instead of pretending to follow.
class _LyricsFace extends StatefulWidget {
  const _LyricsFace({required this.songId, required this.onTap});

  final int songId;
  final VoidCallback onTap;

  @override
  State<_LyricsFace> createState() => _LyricsFaceState();
}

class _LyricsFaceState extends State<_LyricsFace> {
  final ScrollController _scroll = ScrollController();
  String _plain = '';
  List<LrcLine> _lines = const [];
  List<String> _plainLines = const [];
  bool _approx = false;
  bool _loaded = false;
  int _last = -1;
  List<GlobalKey> _keys = const [];
  double _lastSize = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _LyricsFace old) {
    super.didUpdateWidget(old);
    if (old.songId != widget.songId) {
      _last = -1;
      _loaded = false;
      _lines = const [];
      _plainLines = const [];
      _approx = false;
      _plain = '';
      _load();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await db.getLyrics(widget.songId);
      if (!mounted) return;
      setState(() {
        _plain = l?.plain ?? '';
        final synced = l?.synced;
        _lines = (synced == null || synced.trim().isEmpty)
            ? const <LrcLine>[]
            : parseLrc(synced);
        _approx = false;
        _plainLines = _lines.isNotEmpty
            ? const <String>[]
            : _plain
                .split(RegExp(r'\r?\n'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
            onTap: widget.onTap,
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : _lines.isNotEmpty
                    ? _synced(scheme)
                    : _plainLines.length >= 2
                        ? _estimated(scheme)
                        : _plainView(scheme),
          ),
        ),
      ],
    );
  }

  /// Plain lyrics: spread the lines over the song, weighted by length, after
  /// a short lead-in and before a short tail. It is a guess, so it is labelled.
  List<LrcLine> _estimate(Duration total) {
    final ms = total.inMilliseconds;
    final lead = (ms * 0.05).round();
    final span = (ms * 0.90).round();
    final weights = [for (final t in _plainLines) t.runes.length + 8];
    final sum = weights.fold<int>(0, (a, b) => a + b);
    var acc = 0;
    final out = <LrcLine>[];
    for (var i = 0; i < _plainLines.length; i++) {
      out.add(LrcLine(Duration(milliseconds: lead + (span * acc / sum).round()), _plainLines[i]));
      acc += weights[i];
    }
    return out;
  }

  Widget _estimated(ColorScheme scheme) {
    final total = audioHandler.mediaItem.value?.duration;
    if (total == null || total.inMilliseconds <= 0) return _plainView(scheme);
    final lines = _estimate(total);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            tr('تزامن تقريبي'),
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(child: _synced(scheme, lines)),
      ],
    );
  }

  Widget _plainView(ColorScheme scheme) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            tr('كلمات من غير توقيت'),
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: ValueListenableBuilder<double>(
              valueListenable: AppSettings.lyricsFontSize,
              builder: (context, size, _) => Text(
                _plain,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: size,
                  height: 1.8,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _synced(ColorScheme scheme, [List<LrcLine>? given]) {
    final lines = given ?? _lines;
    if (_keys.length != lines.length) {
      _keys = List<GlobalKey>.generate(lines.length, (_) => GlobalKey());
      _last = -1;
    }
    return ValueListenableBuilder<double>(
      valueListenable: AppSettings.lyricsFontSize,
      builder: (context, size, _) => StreamBuilder<Duration>(
        stream: AudioService.position,
        builder: (context, snap) {
          final pos = snap.data ?? Duration.zero;
          var current = -1;
          for (var i = 0; i < lines.length; i++) {
            if (lines[i].time <= pos) {
              current = i;
            } else {
              break;
            }
          }
          if ((current != _last || size != _lastSize) && current >= 0) {
            _last = current;
            _lastSize = size;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final ctx = _keys[current].currentContext;
              if (ctx == null || !mounted) return;
              Scrollable.ensureVisible(
                ctx,
                alignment: 0.5,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
              );
            });
          }
          return SingleChildScrollView(
            controller: _scroll,
            child: Column(
              children: [
                for (var i = 0; i < lines.length; i++)
                  InkWell(
                    key: _keys[i],
                    onTap: () => audioHandler.seek(lines[i].time),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      child: Center(
                        child: Text(
                          lines[i].text,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: i == current ? size + 3 : size - 2,
                            height: 1.5,
                            fontWeight: i == current ? FontWeight.bold : FontWeight.normal,
                            color: i == current
                                ? scheme.primary
                                : scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    ),
                  ),
                SizedBox(height: 80),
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
