import 'package:audio_service/audio_service.dart';
import '../core/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;

import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:on_audio_query_pluse/on_audio_query.dart';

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

/// Set while the player is open, so a drag that started on the mini player can
/// finish smoothly: 1 opens, 0 closes and pops.
void Function(double target, [double velocity])? playerSettle;

/// Pushes the player. [animateIn] is false when the finger already opened it.
void openPlayer(BuildContext context, {bool animateIn = true, double from = 0}) {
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
  bool _volume = false;
  bool _allowPop = false;
  double _dragFrom = 1;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..addListener(() => playerDrag.value = _anim.value);

  @override
  void initState() {
    super.initState();
    playerSettle = _settle;
    if (widget.animateIn) {
      _anim.value = 0;
      _anim.animateTo(1, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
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
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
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
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<double>(
      valueListenable: playerDrag,
      builder: (context, p, _) {
        final mq = MediaQuery.of(context);
        final h = mq.size.height;
        // The card starts as the mini player pill and grows to the whole
        // screen: its top edge, side margins, bottom margin and corners all
        // follow the finger together.
        final pillBottom = 8 + mq.padding.bottom;
        final top = (h - pillBottom - 64) * (1 - p);
        final side = 12.0 * (1 - p);
        final bottom = pillBottom * (1 - p);
        final radius = 32.0 * (1 - p);
        final fade = ((p - 0.15) / 0.55).clamp(0.0, 1.0);
        return PopScope(
          canPop: _allowPop,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _settle(0);
          },
          child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => _settle(0),
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.35 * p)),
              ),
            ),
            Positioned(
              left: side,
              right: side,
              top: top,
              bottom: bottom,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: ColoredBox(
                  color: Color.lerp(scheme.primaryContainer, scheme.surface, p)!,
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minWidth: mq.size.width,
                    maxWidth: mq.size.width,
                    minHeight: h,
                    maxHeight: h,
                    child: Opacity(opacity: fade, child: _page(context)),
                  ),
                ),
              ),
            ),
          ],
          ),
        );
      },
    );
  }

  Widget _page(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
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
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: _dragStart,
                      onVerticalDragUpdate: _dragUpdate,
                      onVerticalDragEnd: _dragEnd,
                      child: Column(
                        children: [
                          Container(
                            width: 44,
                            height: 4,
                            margin: const EdgeInsets.only(top: 6),
                            decoration: BoxDecoration(
                              color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Padding(
                      padding: EdgeInsets.fromLTRB(8, 0, 8, 0),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: tr('تصغير'),
                            icon: Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                            onPressed: () => _settle(0),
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
    final lyricsOn = _lyricsView && songId != null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _lyricsView && songId != null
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
  static const double _lineHeight = 46;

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
    return StreamBuilder<Duration>(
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
        if (current != _last && current >= 0) {
          _last = current;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_scroll.hasClients) return;
            final target = current * _lineHeight -
                _scroll.position.viewportDimension / 2 +
                _lineHeight / 2;
            _scroll.animateTo(
              target.clamp(0.0, _scroll.position.maxScrollExtent),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          });
        }
        return ListView.builder(
          controller: _scroll,
          itemCount: lines.length,
          itemExtent: _lineHeight,
          itemBuilder: (context, i) {
            final active = i == current;
            return InkWell(
              onTap: () => audioHandler.seek(lines[i].time),
              child: Center(
                child: Text(
                  lines[i].text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: active ? 20 : 16,
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                    color: active
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
            );
          },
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
              Material(
                color: Theme.of(context).colorScheme.primary,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: playing ? audioHandler.pause : audioHandler.play,
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 40,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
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
