import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;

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

/// 0 = only the mini player shows, 1 = the player is fully open. A drag moves
/// it, so the sheet follows the finger instead of jumping.
final ValueNotifier<double> playerDrag = ValueNotifier<double>(1);

/// Where the mini player pill sits on screen right now, measured by the pill
/// itself. The morph starts every element from there.
final ValueNotifier<Rect?> miniPillRect = ValueNotifier<Rect?>(null);

/// Set while the player is open, so a drag that started on the mini player can
/// finish smoothly: 1 opens, 0 closes and pops.
void Function(double target, [double velocity])? playerSettle;

/// True while the player screen is on the navigator, so a second tap on the
/// pill cannot stack a second one.
bool playerOpen = false;

/// Pushes the player. [animateIn] is false when the finger already opened it.
void openPlayer(BuildContext context, {bool animateIn = true, double from = 0}) {
  if (playerOpen) return;
  playerDrag.value = from;
  navKey.currentState?.push(PlayerRoute(animateIn: animateIn));
}

/// Zero-length route: the sheet draws its own slide, driven by [playerDrag].
class PlayerRoute extends PageRouteBuilder<void> {
  PlayerRoute({required bool animateIn})
      : super(
          settings: const RouteSettings(name: '/now'),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          opaque: false,
          barrierColor: Colors.transparent,
          pageBuilder: (_, __, ___) => NowPlayingPage(animateIn: animateIn),
        );
}

class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({super.key, this.animateIn = true});

  /// False when the user dragged the player open.
  final bool animateIn;

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage>
    with SingleTickerProviderStateMixin {
  bool _lyricsView = false;
  double _dragFrom = 1;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..addListener(() => playerDrag.value = _anim.value);

  @override
  void initState() {
    super.initState();
    playerOpen = true;
    playerSettle = _settle;
    if (widget.animateIn) {
      _anim.value = 0;
      _anim.animateTo(1, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    playerOpen = false;
    if (playerSettle == _settle) playerSettle = null;
    _anim.dispose();
    super.dispose();
  }

  /// Settles the sheet at [target] with a spring that starts from where the
  /// finger let go, with the finger's speed ([velocity] in sheets per second,
  /// positive opens). Closing pops the page when it gets there.
  Future<void> _settle(double target, [double velocity = 0]) async {
    final from = playerDrag.value;
    if ((from - target).abs() < 0.005 && velocity.abs() < 0.2) {
      playerDrag.value = target;
      if (target == 0) _close();
      return;
    }
    _anim.stop();
    _anim.value = from;
    await _anim.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 420, damping: 38),
      from,
      target,
      velocity,
      snapToEnd: true,
    ));
    if (target == 0) _close();
  }

  /// Pops the page once the card is back at the pill. Back gestures are
  /// caught earlier and animated down first.
  void _close() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      Navigator.of(context).pop();
    });
  }

  void _dragStart(DragStartDetails _) {
    _anim.stop();
    _dragFrom = playerDrag.value;
  }

  void _dragUpdate(DragUpdateDetails d) {
    final h = MediaQuery.of(context).size.height;
    _dragFrom = (_dragFrom - d.delta.dy / h).clamp(0.0, 1.0);
    playerDrag.value = _dragFrom;
  }

  void _dragEnd(DragEndDetails d) {
    final h = MediaQuery.of(context).size.height;
    final v = (d.primaryVelocity ?? 0) / h * -1;
    final open = v > 0.8 || (v.abs() <= 0.8 && playerDrag.value > 0.75);
    _settle(open ? 1 : 0, v);
  }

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
    // Back closes the player the same way the chevron does, with the card
    // folding back into the pill, instead of dropping the route.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _settle(0);
      },
      child: ValueListenableBuilder<double>(
      valueListenable: playerDrag,
      builder: (context, p, _) {
        // Fully closed: draw nothing at all, so a route that is still on the
        // navigator cannot leave an empty card over the mini player.
        if (p <= 0.001) return const SizedBox.shrink();
        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          builder: (context, snap) {
            final item = snap.data;
            final raw = item?.extras?['songId'];
            final songId = raw is int ? raw : null;
            return _morph(context, p, item, songId);
          },
        );
      },
      ),
    );
  }

  /// How far one piece is into its own part of the morph: 0 before [from],
  /// 1 after [to]. Every piece has its own window, so they arrive one after
  /// another instead of all at once.
  static double _step(double p, double from, double to) =>
      ((p - from) / (to - from)).clamp(0.0, 1.0);

  static Rect _between(Rect from, Rect to, double t) => Rect.lerp(from, to, t) ?? to;

  Widget _at(Rect r, Widget child, {double opacity = 1}) {
    final o = opacity.clamp(0.0, 1.0);
    return Positioned(
      left: r.left,
      top: r.top,
      width: r.width,
      height: r.height,
      child: IgnorePointer(
        ignoring: o <= 0.02,
        child: Opacity(opacity: o, child: child),
      ),
    );
  }

  /// The whole transition, driven by the drag progress [p]. Every piece starts
  /// where the mini player pill has it and ends where the player has it, so
  /// nothing slides in like a curtain: the cover grows out of the pill, the
  /// text follows it, and the buttons arrive one after another.
  Widget _morph(BuildContext context, double p, MediaItem? item, int? songId) {
    final scheme = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final h = mq.size.height;
    final w = mq.size.width;
    final geo = _Geo(size: mq.size, pad: mq.padding);
    final pill = miniPillRect.value ??
        Rect.fromLTWH(12, h - mq.padding.bottom - 80, w - 24, 64);

    // The pill's own slots, in screen coordinates. They follow the layout in
    // mini_player.dart: cover 44 at 10, text at 66, four buttons on the right.
    final pillArt = Rect.fromLTWH(pill.left + 10, pill.top + 10, 44, 44);
    final textLeft = pill.left + 66;
    final textWidth = (pill.width - 66 - 176).clamp(40.0, 600.0);
    final pillTitle = Rect.fromLTWH(textLeft, pill.top + 11, textWidth, 22);
    final pillArtist = Rect.fromLTWH(textLeft, pill.top + 34, textWidth, 18);
    final pillPlay = Rect.fromCenter(
        center: Offset(pill.right - 106, pill.center.dy), width: 40, height: 40);
    final pillPrev = Rect.fromCenter(
        center: Offset(pill.right - 66, pill.center.dy), width: 40, height: 40);
    final pillNext = Rect.fromCenter(
        center: Offset(pill.right - 146, pill.center.dy), width: 40, height: 40);
    final pillQueue = Rect.fromCenter(
        center: Offset(pill.right - 26, pill.center.dy), width: 40, height: 40);

    final tArt = _step(p, 0.00, 0.62);
    final tTitle = _step(p, 0.08, 0.70);
    final tArtist = _step(p, 0.16, 0.78);
    final tPlay = _step(p, 0.20, 0.80);
    final tPrev = _step(p, 0.28, 0.86);
    final tNext = _step(p, 0.32, 0.90);
    final tQueue = _step(p, 0.36, 0.92);
    final tActions = _step(p, 0.46, 0.95);
    final tSeek = _step(p, 0.52, 1.00);
    final tExtras = _step(p, 0.55, 0.98);
    final tHeader = _step(p, 0.58, 1.00);

    final lyricsOn = _lyricsView && songId != null;
    // Lyrics take the room between the top bar and the queue/heart/add row,
    // and the title and artist step aside for them.
    final lyricsRect = Rect.fromLTRB(
      12,
      geo.header.bottom + 4,
      w - 12,
      geo.actions.top - 4,
    );
    final titleAlign = Alignment.lerp(Alignment.centerLeft, Alignment.center, tTitle)!;
    final artistAlign = Alignment.lerp(Alignment.centerLeft, Alignment.center, tArtist)!;

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // While the lyrics are open their list scrolls, so the drag that
        // pulls the player down is only on the top bar then.
        onVerticalDragStart: lyricsOn ? null : _dragStart,
        onVerticalDragUpdate: lyricsOn ? null : _dragUpdate,
        onVerticalDragEnd: lyricsOn ? null : _dragEnd,
        child: Stack(
          children: [
            // The player's own background, fading in behind everything.
            Positioned.fill(
              child: Opacity(
                opacity: _step(p, 0, 0.5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        scheme.surface,
                        Color.alphaBlend(
                          scheme.primary.withValues(alpha: 0.28),
                          scheme.surface,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (item == null)
              Center(child: Text(tr('مفيش حاجة شغالة')))
            else ...[
              _at(
                _between(pillArt, lyricsOn ? lyricsRect : geo.art, tArt),
                lyricsOn
                    ? _LyricsFace(songId: songId!, onTap: () => _toggleLyrics(songId))
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: songId == null ? null : () => _toggleLyrics(songId),
                        child: _artFace(context, songId, 22 + 6 * tArt),
                      ),
              ),
              if (!lyricsOn) ...[
              _at(
                _between(pillTitle, geo.title, tTitle),
                Align(
                  alignment: titleAlign,
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15 + 9 * tTitle,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              _at(
                _between(pillArtist, geo.artist, tArtist),
                Align(
                  alignment: artistAlign,
                  child: Text(
                    item.artist ?? tr('فنان غير معروف'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5 + 2.5 * tArtist,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              ],
              _at(
                _between(pillPrev, geo.prev, tPrev),
                _icon(Icons.skip_previous_rounded, 26 + 14 * tPrev,
                    audioHandler.skipToPrevious),
              ),
              _at(
                _between(pillNext, geo.next, tNext),
                _icon(Icons.skip_next_rounded, 26 + 14 * tNext, audioHandler.skipToNext),
              ),
              _at(_between(pillPlay, geo.play, tPlay), _play(context, tPlay)),
              _at(
                _between(pillQueue, geo.queueAction, tQueue),
                _icon(Icons.queue_music_rounded, 24 + 4 * tQueue, () => _openQueue()),
              ),
              _at(geo.shuffle, _shuffle(context), opacity: tExtras),
              _at(geo.repeat, _repeat(context), opacity: tExtras),
              _at(geo.heart, _heart(songId), opacity: tActions),
              _at(geo.add, _add(songId), opacity: tActions),
              _at(geo.seek, _SeekBar(duration: item.duration ?? Duration.zero), opacity: tSeek),
              _at(
                geo.header,
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: _dragStart,
                  onVerticalDragUpdate: _dragUpdate,
                  onVerticalDragEnd: _dragEnd,
                  child: _headerRow(context),
                ),
                opacity: tHeader,
              ),
            ],
          ],
        ),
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

  Widget _headerRow(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: tr('تصغير'),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          onPressed: () => _settle(0),
        ),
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
