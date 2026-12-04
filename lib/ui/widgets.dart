import 'package:flutter/material.dart';
import '../data/database.dart' show Song;
import '../data/queries.dart';
import '../core/i18n.dart';
import '../core/audio_tools.dart';
import '../core/settings.dart';
import '../main.dart' show db, audioHandler, ensureAudio;
import 'playlist_sheet.dart';
import 'song_tile.dart' show playFrom, showMessage, withAudio;
import 'songs_tab.dart' show SongList, SongsTab;

/// Spacing and type scale used everywhere, so screens line up.
class Gap {
  static const double page = 16; // side margin of lists
  static const double tile = 48; // rounded square art
  static const double row = 68; // list row height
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
          if (countText.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text('\u00b7', style: grey.copyWith(color: scheme.outline)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                countText,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: grey.copyWith(color: scheme.outline),
              ),
            ),
          ],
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
          if (actions.isNotEmpty) const SizedBox(width: 8),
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
    iconSize: 24,
    color: on ? Colors.redAccent : scheme.onSurface,
    icon: Icon(icon),
    onPressed: onTap,
  );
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
      padding: EdgeInsetsDirectional.only(end: rail ? 40 : 0, bottom: 12),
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
          end: 4,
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
                    width: 20,
                    height: height,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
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
  const ArtTile({super.key, required this.child, this.size = Gap.tile, this.radius = 12});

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

typedef OpenDrill = void Function(
  String title,
  Widget body, {
  VoidCallback? onPlayAll,
  int? count,
  List<Song>? songs,
  List<Song>? favSongs,
  String? folderPath,
  List<String>? crumbs,
  bool wrapList,
});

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

  /// Positions in the play queue, picked on the queue screen.
  final Set<int> slots = <int>{};

  void clear() {
    songs.clear();
    folders.clear();
    slots.clear();
  }

  bool get active => songs.isNotEmpty || folders.isNotEmpty || slots.isNotEmpty;
  int get count => songs.length + folders.length + slots.length;

  bool hasSong(int id) => songs.contains(id);
  bool hasFolder(String path) => folders.contains(path);
  bool hasSlot(int index) => slots.contains(index);

  void toggleSong(int id) {
    if (!songs.remove(id)) songs.add(id);
  }

  void toggleFolder(String path) {
    if (!folders.remove(path)) folders.add(path);
  }

  void toggleSlot(int index) {
    if (!slots.remove(index)) slots.add(index);
  }
}

final Selection selection = Selection();

/// Bumped on every change of [selection], so the top bar and the rows redraw.
final ValueNotifier<int> selectionTick = ValueNotifier<int>(0);

void selectionChanged() => selectionTick.value++;

void clearSelection() {
  selection.clear();
  selectionChanged();
}

/// Back while rows are picked leaves selection mode; it never leaves the
/// screen or the app. Once nothing is picked, Back does what the screen
/// normally does: [onPop] when the screen handles it itself (a folder level),
/// otherwise the route pops.
class SelectionBackGuard extends StatelessWidget {
  const SelectionBackGuard({super.key, required this.child, this.canPop = true, this.onPop});

  final Widget child;

  /// Whether Back may leave this screen when no rows are picked.
  final bool canPop;

  /// Runs when Back is pressed inside the screen and nothing is picked.
  final VoidCallback? onPop;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: selectionTick,
      builder: (context, _, __) => PopScope(
        canPop: canPop && !selection.active,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (selection.active) {
            clearSelection();
            return;
          }
          onPop?.call();
        },
        child: child,
      ),
    );
  }
}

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
  clearSelection();
  await playFrom(context, list, 0);
}

/// The rows the list on screen can select, so Select all knows what "all"
/// means there. Each list publishes its own while it is on screen.
class SelectableScope {
  const SelectableScope({
    this.songIds = const [],
    this.folderPaths = const [],
    this.slots = const [],
  });

  final List<int> songIds;
  final List<String> folderPaths;
  final List<int> slots;

  int get total => songIds.length + folderPaths.length + slots.length;
}

SelectableScope? _scope;

/// Publishes [scope] while it is built and drops it when the list goes away.
class SelectableScopeRegistrar extends StatefulWidget {
  const SelectableScopeRegistrar({super.key, required this.scope, required this.child});

  final SelectableScope scope;
  final Widget child;

  @override
  State<SelectableScopeRegistrar> createState() => _SelectableScopeRegistrarState();
}

class _SelectableScopeRegistrarState extends State<SelectableScopeRegistrar> {
  @override
  void initState() {
    super.initState();
    _scope = widget.scope;
  }

  @override
  void didUpdateWidget(SelectableScopeRegistrar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scope = widget.scope;
  }

  @override
  void dispose() {
    if (identical(_scope, widget.scope)) _scope = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Round check box that slides in at the start of a row while rows are picked.
class PickCheck extends StatelessWidget {
  const PickCheck({super.key, required this.picked});

  final bool picked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: picked ? scheme.primary : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: picked ? scheme.primary : scheme.onSurfaceVariant,
          width: 2,
        ),
      ),
      child: picked ? Icon(Icons.check_rounded, size: 16, color: scheme.onPrimary) : null,
    );
  }
}

/// Row artwork with a round check box before it while rows are picked, the
/// way Samsung Music draws a picked list.
class PickTile extends StatelessWidget {
  const PickTile({
    super.key,
    required this.child,
    required this.selecting,
    required this.picked,
    this.size = Gap.tile,
  });

  final Widget child;
  final bool selecting;
  final bool picked;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (!selecting) return child;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PickCheck(picked: picked),
        const SizedBox(width: 14),
        child,
      ],
    );
  }
}

/// Picks everything the list on screen can pick, or clears it when it all is
/// already picked.
Widget selectionSelectAll(BuildContext context) {
  final scope = _scope;
  if (scope == null || scope.total == 0) return const SizedBox.shrink();
  final all = selection.count >= scope.total;
  return IconButton(
    tooltip: tr(all ? 'إلغاء التحديد' : 'تحديد الكل'),
    icon: Icon(all ? Icons.done_all_rounded : Icons.select_all_rounded),
    onPressed: () {
      if (all) {
        clearSelection();
        return;
      }
      selection.songs.addAll(scope.songIds);
      selection.folders.addAll(scope.folderPaths);
      selection.slots.addAll(scope.slots);
      selectionChanged();
    },
  );
}

/// The round check box at the start of the top bar: picks everything on the
/// screen, or clears it when everything is already picked.
Widget selectionAllBox(BuildContext context) {
  final scope = _scope;
  final all = scope != null && scope.total > 0 && selection.count >= scope.total;
  return IconButton(
    tooltip: tr(all ? 'إلغاء التحديد' : 'تحديد الكل'),
    icon: PickCheck(picked: all),
    onPressed: () {
      if (scope == null || scope.total == 0) return;
      if (all) {
        clearSelection();
        return;
      }
      selection.songs.addAll(scope.songIds);
      selection.folders.addAll(scope.folderPaths);
      selection.slots.addAll(scope.slots);
      selectionChanged();
    },
  );
}

/// The top bar while rows are picked: pick-all box, how many, close. The tabs
/// under it stay where they are.
AppBar selectionAppBar(BuildContext context, {PreferredSizeWidget? bottom}) {
  final scheme = Theme.of(context).colorScheme;
  return AppBar(
    backgroundColor: scheme.surface,
    leading: selectionAllBox(context),
    title: Text(
      tr('${selection.count} محدد'),
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    actions: [
      IconButton(
        tooltip: tr('إلغاء'),
        icon: const Icon(Icons.close_rounded),
        onPressed: clearSelection,
      ),
      const SizedBox(width: 4),
    ],
    bottom: bottom,
  );
}

/// The bar that replaces the mini player while rows are picked: play, add to a
/// playlist, share, and a last slot that is either the rest of the actions or,
/// on the queue, removing the picked rows from it.
class SelectionBottomBar extends StatelessWidget {
  const SelectionBottomBar({super.key, this.queue = false});

  final bool queue;

  Widget _item(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 58,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 24, color: scheme.onSurface),
              const SizedBox(height: 3),
              Text(label, style: TextStyle(fontSize: 11.5, color: scheme.onSurface)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            _item(context, Icons.play_arrow_rounded, tr('تشغيل'), () => playSelection(context)),
            _item(context, Icons.add_rounded, tr('إضافة'),
                () => runSelectionAction(context, 'playlist')),
            _item(context, Icons.share_outlined, tr('مشاركة'), () => shareSelection(context)),
            if (queue)
              _item(context, Icons.remove_circle_outline_rounded, tr('إزالة'),
                  () => removeSelectionFromQueue(context))
            else
              Expanded(
                child: PopupMenuButton<String>(
                  tooltip: tr('المزيد'),
                  onSelected: (v) => runSelectionAction(context, v),
                  itemBuilder: (_) => selectionMenu(),
                  child: SizedBox(
                    height: 58,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.more_vert_rounded, size: 24, color: scheme.onSurface),
                        const SizedBox(height: 3),
                        Text(tr('المزيد'),
                            style: TextStyle(fontSize: 11.5, color: scheme.onSurface)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Hands the picked songs to the phone's share sheet, as files.
Future<void> shareSelection(BuildContext context) async {
  final list = await selectionSongs();
  if (list.isEmpty) {
    if (context.mounted) showMessage(context, tr('مفيش أغاني في التحديد'));
    return;
  }
  await AudioTools.shareSongs([for (final s in list) s.id]);
}

/// The selection controls, drawn in the row under the tabs in place of the
/// path and sort row, so picking rows never moves the app bar or the tabs.
Widget selectionRow(BuildContext context, {List<Widget> actions = const []}) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 6, 6),
    child: SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            tooltip: tr('إلغاء'),
            icon: const Icon(Icons.close_rounded),
            onPressed: clearSelection,
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              tr('${selection.count} محدد'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          ...actions,
          const SizedBox(width: 2),
        ],
      ),
    ),
  );
}

/// The controls every list shows while rows are picked: all, play, more.
List<Widget> selectionActions(BuildContext context) => [
      selectionSelectAll(context),
      IconButton(
        tooltip: tr('تشغيل المحدد'),
        icon: const Icon(Icons.play_arrow_rounded, size: 30),
        onPressed: () => playSelection(context),
      ),
      PopupMenuButton<String>(
        tooltip: tr('المزيد'),
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (v) => runSelectionAction(context, v),
        itemBuilder: (_) => selectionMenu(),
      ),
    ];

/// The extra things a picked set of songs can be sent to.
List<PopupMenuEntry<String>> selectionMenu() => [
      PopupMenuItem(value: 'queue', child: Text(tr('إضافة لقائمة الانتظار'))),
      PopupMenuItem(value: 'playlist', child: Text(tr('إضافة لقائمة تشغيل'))),
      PopupMenuItem(value: 'fav', child: Text(tr('إضافة للمفضلة'))),
      PopupMenuItem(value: 'unqueue', child: Text(tr('إزالة من قائمة الانتظار'))),
    ];

Future<void> runSelectionAction(BuildContext context, String action) async {
  if (action == 'unqueue') {
    await removeSelectionFromQueue(context);
    return;
  }
  final songs = await selectionSongs();
  if (songs.isEmpty) {
    if (context.mounted) showMessage(context, tr('مفيش أغاني في التحديد'));
    return;
  }
  switch (action) {
    case 'queue':
      await withAudio(context, () async {
        for (final song in songs) {
          await audioHandler.addToQueue(song);
        }
      });
      if (context.mounted) showMessage(context, tr('اتضافت لقائمة الانتظار'));
    case 'playlist':
      await showAddToPlaylistSheet(context, [for (final s in songs) s.id]);
    case 'fav':
      final added = await AppSettings.addFavorites([for (final s in songs) s.id]);
      if (!context.mounted) return;
      showMessage(
        context,
        added == 0
            ? tr('كل الأغاني دي في المفضلة خلاص')
            : tr('اتضافت $added أغنية للمفضلة'),
      );
  }
}

/// Takes the picked rows out of the play queue: the queue positions picked on
/// the queue screen, and any queued copy of a picked song.
Future<void> removeSelectionFromQueue(BuildContext context) async {
  try {
    await ensureAudio().timeout(const Duration(seconds: 15));
  } catch (_) {
    if (context.mounted) showMessage(context, tr('خدمة الصوت لسه مابدأتش، جرب تاني بعد ثواني'));
    return;
  }
  final ids = <int>{for (final s in await selectionSongs()) s.id};
  final items = [...audioHandler.queue.value];
  var removed = 0;
  for (var i = items.length - 1; i >= 0; i--) {
    final sid = items[i].extras?['songId'];
    final picked = selection.slots.contains(i) || (sid is int && ids.contains(sid));
    if (!picked) continue;
    await audioHandler.removeFromQueue(i);
    removed++;
  }
  clearSelection();
  if (!context.mounted) return;
  showMessage(
    context,
    removed == 0
        ? tr('مفيش حاجة منهم في قائمة الانتظار')
        : tr('اتشالوا من قائمة الانتظار'),
  );
}

/// The folder in front of the user in the folders tab, so the hide-folders
/// screen can list that level only. Null means the storage root.
final ValueNotifier<String?> folderLevel = ValueNotifier<String?>(null);

/// Adds songs to favourites in one tap, then says how many were new. It only
/// ever takes songs: a folder is never added to favourites.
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

/// One tight row at the top of a folder, album, artist or playlist: its name,
/// how many songs, then sort, favourites and shuffle. No path, no chevrons.
/// One line of text that, when too long, drops its beginning and starts with
/// an ellipsis, so the end (the current folder) always stays visible.
class StartEllipsisText extends StatelessWidget {
  const StartEllipsisText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final dir = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        bool fits(String t) {
          final tp = TextPainter(
            text: TextSpan(text: t, style: style),
            maxLines: 1,
            textDirection: dir,
          )..layout();
          return tp.width <= c.maxWidth;
        }

        var out = text;
        if (!fits(text)) {
          var lo = 0;
          var hi = text.length;
          while (lo < hi) {
            final mid = (lo + hi) ~/ 2;
            if (fits('\u2026${text.substring(mid)}')) {
              hi = mid;
            } else {
              lo = mid + 1;
            }
          }
          out = lo >= text.length ? '\u2026' : '\u2026${text.substring(lo)}';
        }
        return Text(out, maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: style);
      },
    );
  }
}

class DrillHeader extends StatelessWidget {
  const DrillHeader({
    super.key,
    required this.title,
    this.path,
    this.countText = '',
    this.sortOptions,
    this.currentSort,
    this.onSort,
    this.onFavorite,
    this.onShuffle,
  });

  final String title;

  /// Shown instead of the title in tree view: where the folder lives.
  final String? path;

  final String countText;
  final Map<String, String>? sortOptions;
  final String? currentSort;
  final void Function(String key)? onSort;
  final VoidCallback? onFavorite;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(Gap.page, 12, 10, 2),
      child: Row(
        children: [
          Expanded(
            child: path == null
                ? Text(
                    title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  )
                : StartEllipsisText(
                    path!,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
          ),
          if (countText.isNotEmpty)
            Text(
              countText,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          if (sortOptions != null)
            PopupMenuButton<String>(
              tooltip: tr('ترتيب حسب'),
              onSelected: onSort,
              itemBuilder: (_) => [
                for (final e in sortOptions!.entries)
                  PopupMenuItem<String>(
                    value: e.key,
                    child: Row(
                      children: [
                        Expanded(child: Text(tr(e.value))),
                        if (e.key == currentSort) const Icon(Icons.check_rounded, size: 20),
                      ],
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Icon(Icons.sort_rounded, size: 22, color: scheme.onSurface),
              ),
            ),
          if (onFavorite != null)
            rowAction(
              context,
              Icons.favorite_border_rounded,
              tr('إضافة كل الأغاني للمفضلة'),
              onFavorite,
            ),
          if (onShuffle != null)
            rowAction(context, Icons.shuffle_rounded, tr('تشغيل عشوائي'), onShuffle),
        ],
      ),
    );
  }
}

class _Entry {
  _Entry({
    required this.title,
    required this.body,
    this.play,
    this.count,
    this.songs,
    this.favSongs,
    this.folderPath,
    this.crumbs,
    this.wrapList = false,
  });

  final String title;
  final Widget body;
  final VoidCallback? play;
  final int? count;

  /// Every song in this level: play all, shuffle, sort.
  final List<Song>? songs;

  /// The songs the heart favourites: only the ones sitting directly in the
  /// folder, never the ones in its subfolders.
  final List<Song>? favSongs;

  /// Set for folder levels, which keep their own sort.
  final String? folderPath;

  /// Where the folder lives. Only shown in tree view.
  final List<String>? crumbs;

  /// The body is a plain song list, so this host sorts it.
  final bool wrapList;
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
    List<Song>? favSongs,
    String? folderPath,
    List<String>? crumbs,
    bool wrapList = false,
  }) {
    setState(() => _stack.add(_Entry(
          title: title,
          body: body,
          play: onPlayAll,
          count: count,
          songs: songs,
          favSongs: favSongs,
          folderPath: folderPath,
          crumbs: crumbs,
          wrapList: wrapList,
        )));
    _scope();
    _level();
  }

  void _level() {
    if (!widget.folderAware) return;
    folderLevel.value = _stack.isEmpty ? null : _stack.last.folderPath;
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
    if (!top.wrapList) return top.body;
    final songs = top.songs ?? const <Song>[];
    final path = top.folderPath;
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.songSort,
      builder: (context, globalBy, _) =>
          ValueListenableBuilder<Map<String, String>>(
        valueListenable: AppSettings.folderSorts,
        builder: (context, sorts, _) {
          final by = path == null ? globalBy : (sorts[path] ?? globalBy);
          return SongList(songs: SongsTab.sorted(songs, by));
        },
      ),
    );
  }

  Widget _header(BuildContext context, _Entry top) {
    final songs = top.songs;
    final path = top.folderPath;
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.foldersTree,
      builder: (context, _, __) => ValueListenableBuilder<String>(
      valueListenable: AppSettings.songSort,
      builder: (context, globalBy, _) =>
          ValueListenableBuilder<Map<String, String>>(
        valueListenable: AppSettings.folderSorts,
        builder: (context, sorts, _) {
          final by = path == null ? globalBy : (sorts[path] ?? globalBy);
          final favs = top.favSongs ?? songs ?? const <Song>[];
          final crumbs = top.crumbs;
          final tree = AppSettings.foldersTree.value;
          return DrillHeader(
            title: top.title,
            path: tree && crumbs != null && crumbs.isNotEmpty ? crumbs.join(' \u203a ') : null,
            countText: top.count == null ? '' : tr('${top.count} أغنية'),
            sortOptions: songs == null ? null : songSortOptions,
            currentSort: by,
            onSort: path == null
                ? AppSettings.setSongSort
                : (k) => AppSettings.setFolderSort(path, k),
            onFavorite: favs.isEmpty ? null : () => favoriteAll(context, favs),
            onShuffle: (songs == null || songs.isEmpty)
                ? null
                : () => playFrom(context, [...songs]..shuffle(), 0),
          );
        },
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = _stack.isEmpty ? null : _stack.last;
    return SelectionBackGuard(
      canPop: top == null,
      onPop: _pop,
      child: top == null
          ? widget.builder(context, _open)
          : Column(
              children: [
                _header(context, top),
                Expanded(child: _bodyFor(top)),
              ],
            ),
    );
  }
}
