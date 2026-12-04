import 'package:flutter/material.dart';
import '../core/i18n.dart';
import 'design.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../audio/audio_handler.dart' show playingNow;
import '../main.dart';
import 'song_tile.dart';
import 'widgets.dart';
import 'songs_tab.dart';

/// Top of the folder tree: the phone's storage root when the songs live there.
String treeRootOfPaths(List<String> folders) {
  const std = '/storage/emulated/0';
  if (folders.isEmpty) return std;
  if (folders.every((f) => f == std || f.startsWith('$std/'))) return std;
  var common = folders.first.split('/');
  for (final f in folders) {
    final p = f.split('/');
    var i = 0;
    while (i < common.length && i < p.length && common[i] == p[i]) {
      i++;
    }
    common = common.sublist(0, i);
  }
  final out = common.join('/');
  return out.isEmpty ? std : out;
}

String treeRootOf(List<Song> all) =>
    treeRootOfPaths([for (final s in all) s.folder]);

/// Where a folder lives, from the storage root down, for the tree view.
List<String> _crumbsOf(String path) {
  var parts = path.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length > 2 && parts[0] == 'storage') {
    parts = parts.sublist(parts[1] == 'emulated' ? 3 : 2);
  }
  return parts.isEmpty ? [path] : parts;
}

class _Group {
  _Group(this.name, this.subtitle, [this.path = '']);
  final String name;
  final String subtitle;
  final String path;
  final List<Song> songs = [];
  int subFolders = 0;
  final Set<String> albums = {};
}

List<_Group> _groupSongs(
  List<Song> songs,
  String Function(Song) key,
  String unknown,
  String Function(Song) subtitleOf,
) {
  final map = <String, _Group>{};
  for (final s in songs) {
    final k = key(s).trim();
    final g = map.putIfAbsent(
      k,
      () => _Group(k.isEmpty ? unknown : k, subtitleOf(s)),
    );
    g.songs.add(s);
    g.albums.add(s.album);
  }
  final out = map.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  return out;
}

int _totalSize(_Group g) => g.songs.fold(0, (a, b) => a + SongsTab.sizeOf(b));
int _totalDuration(_Group g) => g.songs.fold(0, (a, b) => a + b.durationMs);
int _newest(_Group g) => g.songs.fold(0, (a, b) => b.dateAddedSec > a ? b.dateAddedSec : a);

List<_Group> _sortGroups(List<_Group> groups, String by) {
  switch (by) {
    case 'count':
      groups.sort((a, b) => b.songs.length.compareTo(a.songs.length));
    case 'added':
      groups.sort((a, b) => _newest(b).compareTo(_newest(a)));
    case 'duration':
      groups.sort((a, b) => _totalDuration(b).compareTo(_totalDuration(a)));
    case 'size':
      final sizes = {for (final g in groups) g: _totalSize(g)};
      groups.sort((a, b) => sizes[b]!.compareTo(sizes[a]!));
  }
  return groups;
}

class AlbumsTab extends StatelessWidget {
  const AlbumsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DrillHost(builder: (context, open) => _build(context, open));
  }

  Widget _build(BuildContext context, OpenDrill open) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? <Song>[],
              (s) => s.album,
              tr('ألبوم غير معروف'),
              (s) => s.artist.isEmpty ? tr('فنان غير معروف') : s.artist,
            ),
            by,
          );
          return Column(
            children: [
              SortRow(
                label: tr(groupSortOptions[by] ?? ''),
                countText: tr('${groups.length} ألبوم'),
                options: groupSortOptions,
                current: by,
                onPick: AppSettings.setGroupSort,
              ),
              Expanded(child: _AlbumGrid(groups: groups, open: open)),
            ],
          );
        },
      ),
    );
  }
}

class ArtistsTab extends StatelessWidget {
  const ArtistsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DrillHost(builder: (context, open) => _build(context, open));
  }

  Widget _build(BuildContext context, OpenDrill open) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? <Song>[],
              (s) => s.artist,
              tr('فنان غير معروف'),
              (s) => '',
            ),
            by,
          );
          return Column(
            children: [
              SortRow(
                label: tr(groupSortOptions[by] ?? ''),
                countText: tr('${groups.length} فنان'),
                options: groupSortOptions,
                current: by,
                onPick: AppSettings.setGroupSort,
              ),
              Expanded(
                child: _GroupList(
                  groups: groups,
                  icon: Icons.person_outline_rounded,
                  open: open,
                  rail: by == 'name',
                  metaOf: (g) => tr('${g.albums.length} ألبوم | ${g.songs.length} أغنية'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The folders the music is in. Hidden folders do not show; the three dots
/// next to the sort open the screen that hides or shows folders.
class FoldersTab extends StatelessWidget {
  const FoldersTab({super.key});

  @override
  Widget build(BuildContext context) {
    return DrillHost(folderAware: true, builder: (context, open) => _build(context, open));
  }

  Widget _build(BuildContext context, OpenDrill open) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final map = <String, _Group>{};
          for (final s in snap.data ?? <Song>[]) {
            final parts = s.folder.split('/').where((p) => p.isNotEmpty).toList();
            final name = parts.isEmpty ? tr('غير معروف') : parts.last;
            final parent = parts.length >= 2 ? parts[parts.length - 2] : '';
            map.putIfAbsent(s.folder, () => _Group(name, parent, s.folder)).songs.add(s);
          }
          final groups = map.values.toList()..sort((a, b) => a.name.compareTo(b.name));
          for (final g in groups) {
            if (g.path.isEmpty) continue;
            // Only the folders one level down, not every folder below them:
            // a folder with four subfolders says four, even when those hold
            // forty between them.
            final direct = <String>{};
            for (final o in groups) {
              if (o.path.length <= g.path.length + 1) continue;
              if (!o.path.startsWith('${g.path}/')) continue;
              if (o.path.substring(g.path.length + 1).contains('/')) continue;
              direct.add(o.path);
            }
            g.subFolders = direct.length;
          }
          _sortGroups(groups, by);
          return Column(
            children: [
              SortRow(
                label: tr(groupSortOptions[by] ?? ''),
                countText: tr('${groups.length} مجلد'),
                options: groupSortOptions,
                current: by,
                onPick: AppSettings.setGroupSort,
                actions: [
                  rowAction(
                    context,
                    Icons.shuffle_rounded,
                    tr('تشغيل عشوائي'),
                    groups.isEmpty
                        ? null
                        : () => playFrom(context, [for (final g in groups) ...g.songs]..shuffle(), 0),
                  ),
                ],
              ),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: AppSettings.foldersTree,
                  builder: (context, tree, _) => tree
                      ? _FolderLevel(path: treeRootOf(snap.data ?? <Song>[]), all: snap.data ?? <Song>[], open: open)
                      : _GroupList(
                  groups: groups,
                  icon: Icons.folder_outlined,
                  onGroupTap: (g) {
                    final all = snap.data ?? <Song>[];
                    final desc = all
                        .where((x) => x.folder == g.path || x.folder.startsWith('${g.path}/'))
                        .toList();
                    open(
                      g.name,
                      _FolderLevel(path: g.path, all: all, open: open),
                      onPlayAll: () => playFrom(context, desc, 0),
                      count: desc.length,
                      songs: desc,
                      favSongs: g.songs,
                      folderPath: g.path,
                      crumbs: _crumbsOf(g.path),
                    );
                  },
                  open: open,
                  rail: by == 'name',
                  selectable: true,
                  emptyText: tr('مفيش مجلدات ظاهرة. من النقط التلاتة تقدر تظهرها.'),
                  metaOf: (g) => tr('${g.subFolders} مجلد | ${g.songs.length} أغنية'),
                ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GroupList extends StatelessWidget {
  const _GroupList({
    required this.groups,
    required this.icon,
    required this.metaOf,
    required this.open,
    this.rail = false,
    this.header,
    this.onGroupTap,
    this.emptyText = 'مفيش حاجة لسه',
    this.selectable = false,
  });

  final List<_Group> groups;
  final IconData icon;
  final String Function(_Group g) metaOf;
  final OpenDrill open;
  final bool rail;
  final Widget? header;
  final void Function(_Group g)? onGroupTap;
  final String emptyText;

  /// Long press picks folders, to play several of them at once.
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = groups.isEmpty
        ? EmptyState(icon: icon, text: emptyText)
        : ValueListenableBuilder<int>(
            valueListenable: selectionTick,
            builder: (context, _, __) => ValueListenableBuilder(
            valueListenable: playingNow,
            builder: (context, now, _) => SelectableScopeRegistrar(
            scope: SelectableScope(
              folderPaths: selectable ? [for (final g in groups) g.path] : const [],
            ),
            child: IndexedListView(
            count: groups.length,
            showRail: rail,
            nameOf: (i) => groups[i].name,
            itemBuilder: (context, i) {
              final g = groups[i];
              final picked = selectable && selection.hasFolder(g.path);
              final picking = selectable && selection.active;
              // The row that holds the song playing right now.
              final playing = !picking &&
                  !picked &&
                  (g.songs.any((s) => s.id == playingNow.value?.id) ||
                      playingNow.value?.inFolder(g.path) == true);
              return Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
                  ),
                ),
                child: ListTile(
                  contentPadding: EdgeInsetsDirectional.only(start: Gap.page, end: 12),
                  selected: picked,
                  selectedTileColor: scheme.primary.withValues(alpha: 0.08),
                  tileColor: playing ? scheme.primary.withValues(alpha: 0.10) : null,
                  leading: PickTile(
                    selecting: picking,
                    picked: picked,
                    child: ArtTile(child: Icon(icon, color: scheme.onSurface)),
                  ),
                  title: Text(
                    g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: playing ? scheme.primary : null,
                    ),
                  ),
                  subtitle: Text(
                    metaOf(g),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: playing ? TextStyle(color: scheme.primary) : null,
                  ),
                  onLongPress: selectable
                      ? () {
                          selection.toggleFolder(g.path);
                          selectionChanged();
                        }
                      : null,
                  onTap: () {
                    if (selectable && selection.active) {
                      selection.toggleFolder(g.path);
                      selectionChanged();
                      return;
                    }
                    if (onGroupTap != null) {
                      onGroupTap!(g);
                      return;
                    }
                    open(
                      g.name,
                      SongList(songs: g.songs),
                      onPlayAll: () => playFrom(context, g.songs, 0),
                      count: g.songs.length,
                      songs: g.songs,
                      wrapList: true,
                    );
                  },
                ),
              );
            },
          ),
          ),
          ),
          );
    if (header == null) return list;
    return Column(children: [header!, Expanded(child: list)]);
  }
}

/// Songs of one album or artist.
class GroupPage extends StatelessWidget {
  const GroupPage({super.key, required this.title, required this.songs});

  final String title;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: tr('تشغيل الكل'),
            icon: Icon(Icons.play_arrow_rounded),
            onPressed: () => playFrom(context, songs, 0),
          ),
        ],
      ),
      body: SongList(songs: songs, rail: false, selectable: false),
    );
  }
}

/// Albums as big covers, two per row.
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.groups, required this.open});

  final List<_Group> groups;
  final OpenDrill open;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) {
      return const EmptyState(icon: Icons.album_outlined, text: 'مفيش حاجة لسه');
    }
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: playingNow,
      builder: (context, now, _) => GridView.builder(
      padding: EdgeInsets.fromLTRB(Gap.page, 8, Gap.page, 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 18,
        crossAxisSpacing: 16,
        childAspectRatio: 0.80,
      ),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        // An album holding the song playing right now keeps its name lit.
        final playing = g.songs.any((s) => s.id == playingNow.value?.id);
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => open(
            g.name,
            SongList(songs: g.songs),
            onPlayAll: () => playFrom(context, g.songs, 0),
            count: g.songs.length,
            songs: g.songs,
            wrapList: true,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) => QueryArtworkWidget(
                    id: g.songs.first.id,
                    type: ArtworkType.AUDIO,
                    size: 400,
                    artworkWidth: c.maxWidth,
                    artworkHeight: c.maxHeight,
                    artworkFit: BoxFit.cover,
                    artworkBorder: BorderRadius.circular(16),
                    nullArtworkWidget: Container(
                      width: c.maxWidth,
                      height: c.maxHeight,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.music_note_rounded, size: 56, color: scheme.onSurface),
                    ),
                  ),
                ),
              ),
              SizedBox(height: 8),
              Row(
                children: [
                  if (playing) ...[
                    Icon(Icons.graphic_eq_rounded, size: 16, color: scheme.primary),
                    SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: playing ? scheme.primary : null,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                tr('${g.subtitle} | ${g.songs.length} أغنية'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
      ),
    );
  }
}


/// One level of the folder tree: its subfolders first, then its own songs.
class _FolderLevel extends StatelessWidget {
  const _FolderLevel({required this.path, required this.all, required this.open});

  final String path;
  final List<Song> all;
  final OpenDrill open;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<String>(
      valueListenable: AppSettings.songSort,
      builder: (context, globalBy, _) =>
          ValueListenableBuilder<Map<String, String>>(
        valueListenable: AppSettings.folderSorts,
        builder: (context, sorts, _) {
            final by = sorts[path] ?? globalBy;
            final subs = <String, List<Song>>{};
            final direct = <Song>[];
            final prefix = '$path/';
            for (final s in all) {
              if (s.folder == path) {
                direct.add(s);
              } else if (s.folder.startsWith(prefix)) {
                final rest = s.folder.substring(prefix.length);
                final name = rest.split('/').first;
                subs.putIfAbsent(name, () => []).add(s);
              }
            }
            final names = subs.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
            final shown = SongsTab.sorted(direct, by);
            if (names.isEmpty && shown.isEmpty) {
              return const EmptyState(
                icon: Icons.folder_open_rounded,
                text: 'مفيش حاجة هنا',
              );
            }
            return ValueListenableBuilder<int>(
              valueListenable: selectionTick,
              builder: (context, _, __) => ValueListenableBuilder(
              valueListenable: playingNow,
              builder: (context, now, _) => SelectableScopeRegistrar(
              scope: SelectableScope(
                songIds: [for (final s in shown) s.id],
                folderPaths: [for (final name in names) '$prefix$name'],
              ),
              child: ListView(
              children: [
                for (final name in names)
                  Container(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
                      ),
                    ),
                    child: ListTile(
                      contentPadding: EdgeInsetsDirectional.only(start: Gap.page, end: 12),
                      selected: selection.hasFolder('$prefix$name'),
                      selectedTileColor: scheme.primary.withValues(alpha: 0.08),
                      tileColor: !selection.active &&
                              !selection.hasFolder('$prefix$name') &&
                              now?.inFolder('$prefix$name') == true
                          ? scheme.primary.withValues(alpha: 0.10)
                          : null,
                      leading: PickTile(
                        selecting: selection.active,
                        picked: selection.hasFolder('$prefix$name'),
                        child: ArtTile(
                          child: Icon(Icons.folder_outlined, color: scheme.onSurface),
                        ),
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        // Both numbers are for this folder alone: the folders
                        // one level down and the songs sitting right in it.
                        tr('${_subCount(subs[name]!, '$prefix$name')} مجلد | '
                            '${subs[name]!.where((s) => s.folder == '$prefix$name').length} أغنية'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onLongPress: () {
                        selection.toggleFolder('$prefix$name');
                        selectionChanged();
                      },
                      onTap: () {
                        if (selection.active) {
                          selection.toggleFolder('$prefix$name');
                          selectionChanged();
                          return;
                        }
                        open(
                          name,
                          _FolderLevel(path: '$prefix$name', all: all, open: open),
                          onPlayAll: () => playFrom(context, subs[name]!, 0),
                          count: subs[name]!.length,
                          songs: subs[name]!,
                          favSongs: [
                            for (final s in all)
                              if (s.folder == '$prefix$name') s,
                          ],
                          folderPath: '$prefix$name',
                          crumbs: _crumbsOf('$prefix$name'),
                        );
                      },
                    ),
                  ),
                for (var i = 0; i < shown.length; i++)
                  SongTile(
                    song: shown[i],
                    selected: selection.hasSong(shown[i].id),
                    selecting: selection.active,
                    onLongPress: () {
                      selection.toggleSong(shown[i].id);
                      selectionChanged();
                    },
                    onTap: () {
                      if (selection.active) {
                        selection.toggleSong(shown[i].id);
                        selectionChanged();
                        return;
                      }
                      playFrom(context, shown, i);
                    },
                  ),
              ],
            ),
            ),
            ),
            );
        },
      ),
    );
  }

  static int _subCount(List<Song> songs, String path) {
    final set = <String>{};
    final prefix = '$path/';
    for (final s in songs) {
      if (s.folder.startsWith(prefix)) {
        set.add(s.folder.substring(prefix.length).split('/').first);
      }
    }
    return set.length;
  }
}
