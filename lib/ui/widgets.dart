import 'package:flutter/material.dart';
import '../data/database.dart' show Song;
import '../data/queries.dart';
import '../core/i18n.dart';
import '../core/settings.dart';
import '../main.dart' show db;
import 'song_tile.dart' show playFrom, showMessage;
import 'songs_tab.dart' show SongList, SongsTab;

/// Spacing and type scale used everywhere, so screens line up.
class Gap {
  static const double page = 20; // side margin of lists
  static const double tile = 64; // rounded square art
  static const double row = 80; // list row height
}

/// Shows the current sort and the count above a list. It only displays:
/// every choice lives in the top overflow menu.
class SortRow extends StatelessWidget {
  const SortRow({
    super.key,
    required this.label,
    required this.countText,
    this.actions = const [],
    this.options,
    this.current,
    this.onPick,
  });

  final Map<String, String>? options;
  final String? current;
  final void Function(String key)? onPick;

  final List<Widget> actions;

  final String label;
  final String countText;

  Widget _sortLabel(ColorScheme scheme, TextStyle grey) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sort_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: grey)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grey = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(Gap.page, 10, Gap.page, 2),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: options == null
                  ? _sortLabel(scheme, grey)
                  : PopupMenuButton<String>(
                      tooltip: tr('ترتيب حسب'),
                      onSelected: onPick,
                      itemBuilder: (_) => [
                        for (final e in options!.entries)
                          PopupMenuItem<String>(
                            value: e.key,
                            child: Row(
                              children: [
                                Expanded(child: Text(tr(e.value))),
                                if (e.key == current) const Icon(Icons.check_rounded, size: 20),
                              ],
                            ),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: _sortLabel(scheme, grey),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          if (countText.isNotEmpty) Text(countText, maxLines: 1, softWrap: false, style: grey),
          ...actions,
        ],
      ),
    );
  }
}

/// Small round icon button used at the end of a sort row.
Widget rowAction(BuildContext context, IconData icon, String tip, VoidCallback? onTap, {bool on = false}) {
  final scheme = Theme.of(context).colorScheme;
  return IconButton(
    tooltip: tip,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 44, minHeight: 36),
    padding: EdgeInsets.zero,
    iconSize: 26,
    color: on ? Colors.redAccent : scheme.onSurface,
    icon: Icon(icon),
    onPressed: onTap,
  );
}

/// Location chain: storage root, then each folder, with chevrons.
class Breadcrumb extends StatelessWidget {
  const Breadcrumb({super.key, required this.parts, this.onTap, this.trailing});

  final String? trailing;
  final List<String> parts;
  final void Function(int index)? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kids = <Widget>[];
    for (var i = 0; i < parts.length; i++) {
      final last = i == parts.length - 1;
      if (i > 0) {
        kids.add(Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant));
      }
      kids.add(
        InkWell(
          onTap: last || onTap == null ? null : () => onTap!(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              parts[i],
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: last ? FontWeight.w800 : FontWeight.w600,
                color: last ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }
    final list = ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(Gap.page - 4, 0, 8, 0),
      children: [Center(child: Row(children: kids))],
    );
    return SizedBox(
      height: 40,
      child: trailing == null
          ? list
          : Row(
              children: [
                Expanded(child: list),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: Gap.page),
                  child: Text(
                    trailing!,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// First letter used by the index rail: A-Z, an Arabic letter, or #.
String indexLetter(String name) {
  final t = name.trim();
  if (t.isEmpty) return '#';
  var c = t.substring(0, 1).toUpperCase();
  if ('أإآ'.contains(c)) c = 'ا';
  final code = c.codeUnitAt(0);
  final latin = code >= 65 && code <= 90;
  final arabic = code >= 0x0621 && code <= 0x064A;
  return latin || arabic ? c : '#';
}

/// A list with fixed-height rows and a letter rail on the edge that jumps to
/// the first row of a letter. The rail only makes sense for lists sorted by
/// name, so callers turn it off for other sorts.
class IndexedListView extends StatefulWidget {
  const IndexedListView({
    super.key,
    required this.count,
    required this.nameOf,
    required this.itemBuilder,
    this.itemExtent = Gap.row,
    this.showRail = true,
    this.header,
  });

  final int count;
  final String Function(int index) nameOf;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final double itemExtent;
  final bool showRail;
  final Widget? header;

  @override
  State<IndexedListView> createState() => _IndexedListViewState();
}

class _IndexedListViewState extends State<IndexedListView> {
  final ScrollController _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _jump(int index) {
    if (!_c.hasClients) return;
    final max = _c.position.maxScrollExtent;
    _c.jumpTo((index * widget.itemExtent).clamp(0.0, max));
  }

  @override
  Widget build(BuildContext context) {
    final letters = <String>[];
    final firstIndex = <String, int>{};
    if (widget.showRail) {
      for (var i = 0; i < widget.count; i++) {
        final l = indexLetter(widget.nameOf(i));
        if (!firstIndex.containsKey(l)) {
          firstIndex[l] = i;
          letters.add(l);
        }
      }
    }
    final rail = widget.showRail && letters.length > 1;
    final list = ListView.builder(
      controller: _c,
      padding: EdgeInsetsDirectional.only(end: rail ? 30 : 0, bottom: 12),
      itemCount: widget.count,
      itemExtent: widget.itemExtent,
      itemBuilder: widget.itemBuilder,
    );
    if (!rail) return list;
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        list,
        PositionedDirectional(
          end: 6,
          top: 8,
          bottom: 8,
          child: LayoutBuilder(
            builder: (context, c) {
              final slot = (c.maxHeight / letters.length).clamp(10.0, 22.0);
              final height = slot * letters.length;
              void pick(double dy) {
                final i = (dy / slot).floor().clamp(0, letters.length - 1);
                _jump(firstIndex[letters[i]]!);
              }

              return Align(
                alignment: Alignment.center,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) => pick(d.localPosition.dy),
                  onVerticalDragUpdate: (d) => pick(d.localPosition.dy),
                  onTapDown: (d) => pick(d.localPosition.dy),
                  child: Container(
                    width: 22,
                    height: height,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Column(
                      children: [
                        for (final l in letters)
                          SizedBox(
                            height: slot,
                            child: Center(
                              child: Text(
                                l,
                                style: TextStyle(
                                  fontSize: slot >= 16 ? 12 : 9,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Rounded square art tile (Samsung Music style).
class ArtTile extends StatelessWidget {
  const ArtTile({super.key, required this.child, this.size = Gap.tile, this.radius = 18});

  final Widget child;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// Grey small heading above a group of rows.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(28, 20, 20, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

typedef OpenDrill = void Function(String title, Widget body,
    {VoidCallback? onPlayAll,
    int? count,
    List<Song>? songs,
    List<String>? crumbs,
    String? folderPath});

/// The folder, album, artist or playlist the user has open right now, so the
/// search can default to it. Null when a plain list is showing.
class SearchScope {
  const SearchScope(this.name, this.ids);
  final String name;
  final Set<int> ids;
}

final ValueNotifier<SearchScope?> searchScope = ValueNotifier<SearchScope?>(null);

/// Rows the user picked with a long press: songs or whole folders. They are
/// played together once, as a temporary queue; nothing is saved.
class Selection {
  final Set<int> songs = <int>{};
  final Set<String> folders = <String>{};

  void clear() {
    songs.clear();
    folders.clear();
  }

  bool get active => songs.isNotEmpty || folders.isNotEmpty;
  int get count => songs.length + folders.length;

  bool hasSong(int id) => songs.contains(id);
  bool hasFolder(String path) => folders.contains(path);

  void toggleSong(int id) {
    if (!songs.remove(id)) songs.add(id);
  }

  void toggleFolder(String path) {
    if (!folders.remove(path)) folders.add(path);
  }
}

final Selection selection = Selection();

/// Bumped on every change of [selection], so bars and rows redraw.
final ValueNotifier<int> selectionTick = ValueNotifier<int>(0);

void selectionChanged() => selectionTick.value++;

/// Every song picked right now: the chosen songs plus every song inside the
/// chosen folders and their subfolders, in library order.
Future<List<Song>> selectionSongs() async {
  final all = await db.watchAllSongs().first;
  return [
    for (final s in all)
      if (selection.hasSong(s.id) ||
          selection.folders.any((f) => s.folder == f || s.folder.startsWith('$f/')))
        s,
  ];
}

/// Plays the current selection as one temporary queue.
Future<void> playSelection(BuildContext context) async {
  final list = await selectionSongs();
  if (!context.mounted || list.isEmpty) return;
  selection.clear();
  selectionChanged();
  await playFrom(context, list, 0);
}

/// Bar shown while rows are picked: close, how many, play.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: selectionTick,
      builder: (context, _, __) {
        if (!selection.active) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(Gap.page, 6, Gap.page, 6),
          child: Material(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 6, 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('إلغاء'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      selection.clear();
                      selectionChanged();
                    },
                  ),
                  Expanded(
                    child: Text(
                      tr('${selection.count} محدد'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () => playSelection(context),
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: Text(tr('تشغيل المحدد')),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The folder in front of the user in the folders tab, so the hide-folders
/// screen can list that level only. Null means the storage root.
final ValueNotifier<String?> folderLevel = ValueNotifier<String?>(null);

/// Adds every song in [songs] to favourites in one tap, then says how many
/// were new. Used by the heart in the header of every folder or album.
Future<void> favoriteAll(BuildContext context, List<Song> songs) async {
  if (songs.isEmpty) {
    showMessage(context, tr('مفيش أغاني هنا'));
    return;
  }
  final added = await AppSettings.addFavorites([for (final s in songs) s.id]);
  if (!context.mounted) return;
  showMessage(
    context,
    added == 0
        ? tr('كل الأغاني دي في المفضلة خلاص')
        : tr('اتضافت $added أغنية للمفضلة'),
  );
}

class _Entry {
  _Entry(this.title, this.body, this.play, this.count, this.songs, this.crumbs,
      this.folderPath);
  final String title;
  final Widget body;
  final VoidCallback? play;
  final int? count;
  final List<Song>? songs;
  final List<String>? crumbs;
  final String? folderPath;
  int get level => crumbs?.length ?? 1;
}

/// Lets a tab open an album, artist, folder or playlist inside its own page,
/// level after level. The tab strip and mini player stay; the system back
/// button goes up one level.
class DrillHost extends StatefulWidget {
  const DrillHost({super.key, required this.builder, this.folderAware = false});

  final Widget Function(BuildContext context, OpenDrill open) builder;

  /// Only the folders tab publishes its level, so the hide-folders screen
  /// always lists the folder the user is looking at.
  final bool folderAware;

  @override
  State<DrillHost> createState() => _DrillHostState();
}

class _DrillHostState extends State<DrillHost> {
  final List<_Entry> _stack = [];

  void _scope() {
    final top = _stack.isEmpty ? null : _stack.last;
    final songs = top?.songs;
    searchScope.value =
        songs == null ? null : SearchScope(top!.title, {for (final x in songs) x.id});
  }

  void _open(
    String title,
    Widget body, {
    VoidCallback? onPlayAll,
    int? count,
    List<Song>? songs,
    List<String>? crumbs,
    String? folderPath,
  }) {
    setState(() =>
        _stack.add(_Entry(title, body, onPlayAll, count, songs, crumbs, folderPath)));
    _scope();
    _level();
  }

  void _level() {
    if (!widget.folderAware) return;
    folderLevel.value = _stack.isEmpty ? null : _stack.last.folderPath;
  }

  void _popTo(int level) {
    setState(() {
      while (_stack.isNotEmpty && _stack.last.level > level) {
        _stack.removeLast();
      }
    });
    _scope();
    _level();
  }

  void _pop() {
    setState(() {
      if (_stack.isNotEmpty) _stack.removeLast();
    });
    _scope();
    _level();
  }

  @override
  void dispose() {
    if (_stack.isNotEmpty) {
      Future.microtask(() {
        searchScope.value = null;
        if (widget.folderAware) folderLevel.value = null;
      });
    }
    super.dispose();
  }

  Widget _bodyFor(_Entry top) {
    final songs = top.songs;
    if (top.crumbs != null || songs == null) return top.body;
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.songSort,
      builder: (context, globalBy, _) =>
          ValueListenableBuilder<Map<String, String>>(
        valueListenable: AppSettings.folderSorts,
        builder: (context, sorts, _) {
          final by = top.folderPath == null
              ? globalBy
              : (sorts[top.folderPath] ?? globalBy);
          return SongList(songs: SongsTab.sorted(songs, by));
        },
      ),
    );
  }

  Widget _sortRow(BuildContext context, _Entry top) {
    final songs = top.songs;
    if (songs == null) return const SizedBox.shrink();
    final path = top.folderPath;
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.songSort,
      builder: (context, globalBy, _) =>
          ValueListenableBuilder<Map<String, String>>(
        valueListenable: AppSettings.folderSorts,
        builder: (context, sorts, _) {
          final by = path == null ? globalBy : (sorts[path] ?? globalBy);
          return SortRow(
            label: tr(songSortOptions[by] ?? ''),
            countText: '',
            options: songSortOptions,
            current: by,
            onPick: path == null
                ? AppSettings.setSongSort
                : (k) => AppSettings.setFolderSort(path, k),
            actions: [
              rowAction(
                context,
                Icons.favorite_border_rounded,
                tr('إضافة كل الأغاني للمفضلة'),
                songs.isEmpty ? null : () => favoriteAll(context, songs),
              ),
              rowAction(
                context,
                Icons.shuffle_rounded,
                tr('تشغيل عشوائي'),
                songs.isEmpty ? null : () => playFrom(context, [...songs]..shuffle(), 0),
              ),
            ],
          );
        },
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final top = _stack.isEmpty ? null : _stack.last;
    return PopScope(
      canPop: top == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pop();
      },
      child: top == null
          ? widget.builder(context, _open)
          : Column(
              children: [
                Breadcrumb(
                  parts: [tr('التخزين الداخلي'), ...(top.crumbs ?? [top.title])],
                  trailing: top.count == null ? null : tr('${top.count} أغنية'),
                  onTap: _popTo,
                ),
                _sortRow(context, top),
                Expanded(child: _bodyFor(top)),
              ],
            ),
    );
  }
}
