import 'package:flutter/material.dart';
import '../data/database.dart' show Song;
import '../core/i18n.dart';
import '../core/settings.dart';
import 'song_tile.dart' show playFrom;
import 'songs_tab.dart' show SongList;

/// Spacing and type scale used everywhere, so screens line up.
class Gap {
  static const double page = 20; // side margin of lists
  static const double tile = 64; // rounded square art
  static const double row = 80; // list row height
}

/// Shows the current sort and the count above a list. It only displays:
/// every choice lives in the top overflow menu.
class SortRow extends StatelessWidget {
  const SortRow({super.key, required this.label, required this.countText, this.actions = const []});

  final List<Widget> actions;

  final String label;
  final String countText;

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
          Icon(Icons.sort_rounded, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: grey),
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
    constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
    padding: EdgeInsets.zero,
    iconSize: 22,
    color: on ? Colors.redAccent : scheme.onSurfaceVariant,
    icon: Icon(icon),
    onPressed: onTap,
  );
}

/// Location chain: storage root, then each folder, with chevrons.
class Breadcrumb extends StatelessWidget {
  const Breadcrumb({super.key, required this.parts, this.onTap});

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
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: false,
        padding: const EdgeInsetsDirectional.fromSTEB(Gap.page - 4, 0, Gap.page, 0),
        children: [Center(child: Row(children: kids))],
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
    {VoidCallback? onPlayAll, int? count, List<Song>? songs, List<String>? crumbs});

/// The folder, album, artist or playlist the user has open right now, so the
/// search can default to it. Null when a plain list is showing.
class SearchScope {
  const SearchScope(this.name, this.ids);
  final String name;
  final Set<int> ids;
}

final ValueNotifier<SearchScope?> searchScope = ValueNotifier<SearchScope?>(null);

/// Lets a tab open an album, artist, folder or playlist inside its own page.
/// The tab strip and mini player stay; the system back button (or the arrow)
/// closes the detail and returns to the list.
class DrillHost extends StatefulWidget {
  const DrillHost({super.key, required this.builder});

  final Widget Function(BuildContext context, OpenDrill open) builder;

  @override
  State<DrillHost> createState() => _DrillHostState();
}

class _DrillHostState extends State<DrillHost> {
  String? _title;
  Widget? _body;
  VoidCallback? _play;
  int? _count;
  List<Song>? _songs;
  List<String>? _crumbs;
  bool _favOnly = false;

  void _open(String title, Widget body, {VoidCallback? onPlayAll, int? count, List<Song>? songs, List<String>? crumbs}) {
    _songs = songs;
    _crumbs = crumbs;
    _favOnly = false;
    if (songs != null) searchScope.value = SearchScope(title, {for (final x in songs) x.id});
    setState(() {
      _count = count;
      _title = title;
      _body = body;
      _play = onPlayAll;
    });
  }

  @override
  void dispose() {
    if (_body != null) Future.microtask(() => searchScope.value = null);
    super.dispose();
  }

  void _close() => setState(() {
        searchScope.value = null;
        _title = null;
        _body = null;
        _play = null;
        _count = null;
      });

  @override
  Widget build(BuildContext context) {
    final open = _body != null;
    return PopScope(
      canPop: !open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && open) _close();
      },
      child: open
          ? Column(
              children: [
                Breadcrumb(
                  parts: [tr('التخزين الداخلي'), ...(_crumbs ?? [_title ?? ''])],
                  onTap: (i) => _close(),
                ),
                ValueListenableBuilder<Set<int>>(
                  valueListenable: AppSettings.favorites,
                  builder: (context, favs, _) {
                    final songs = _songs;
                    final shown = songs == null
                        ? null
                        : (_favOnly ? songs.where((x) => favs.contains(x.id)).toList() : songs);
                    return Column(
                      children: [
                        SortRow(
                          label: tr('${shown?.length ?? _count ?? 0} أغنية'),
                          countText: '',
                          actions: [
                            if (songs != null)
                              rowAction(
                                context,
                                _favOnly ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                tr('المفضلة'),
                                () => setState(() => _favOnly = !_favOnly),
                                on: _favOnly,
                              ),
                            if (shown != null)
                              rowAction(
                                context,
                                Icons.shuffle_rounded,
                                tr('تشغيل عشوائي'),
                                shown.isEmpty ? null : () => playFrom(context, [...shown]..shuffle(), 0),
                              ),
                          ],
                        ),
                        SizedBox(
                          height: 0,
                          width: 0,
                        ),
                      ],
                    );
                  },
                ),
                Expanded(
                  child: _songs != null && _favOnly
                      ? ValueListenableBuilder<Set<int>>(
                          valueListenable: AppSettings.favorites,
                          builder: (context, favs, _) =>
                              SongList(songs: _songs!.where((x) => favs.contains(x.id)).toList()),
                        )
                      : _body!,
                ),
              ],
            )
          : widget.builder(context, _open),
    );
  }
}
