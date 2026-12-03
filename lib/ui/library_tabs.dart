import 'package:flutter/material.dart';
import 'package:on_audio_query_pluse/on_audio_query.dart';

import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'folders_settings_page.dart';
import 'song_tile.dart';
import 'widgets.dart';
import 'songs_tab.dart';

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

const _groupSortOptions = {'name': 'الاسم', 'count': 'عدد الأغاني'};

List<_Group> _sortGroups(List<_Group> groups, String by) {
  if (by == 'count') {
    groups.sort((a, b) => b.songs.length.compareTo(a.songs.length));
  }
  return groups;
}

class AlbumsTab extends StatelessWidget {
  const AlbumsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? const <Song>[],
              (s) => s.album,
              'ألبوم غير معروف',
              (s) => s.artist.isEmpty ? 'فنان غير معروف' : s.artist,
            ),
            by,
          );
          return Column(
            children: [
              SortRow(
                options: _groupSortOptions,
                value: by,
                onSelected: AppSettings.setGroupSort,
                trailing: [
                  Text('${groups.length} ألبوم', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(width: 12),
                ],
              ),
              Expanded(child: _AlbumGrid(groups: groups)),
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
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final groups = _sortGroups(
            _groupSongs(
              snap.data ?? const <Song>[],
              (s) => s.artist,
              'فنان غير معروف',
              (s) => '',
            ),
            by,
          );
          return Column(
            children: [
              SortRow(
                options: _groupSortOptions,
                value: by,
                onSelected: AppSettings.setGroupSort,
                trailing: [
                  Text('${groups.length} فنان', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(width: 12),
                ],
              ),
              Expanded(
                child: _GroupList(
                  groups: groups,
                  icon: Icons.person_outline_rounded,
                  rail: by == 'name',
                  metaOf: (g) => '${g.albums.length} ألبوم | ${g.songs.length} أغنية',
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

  Widget _card(BuildContext context, String title, List<Song> songs, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: songs.isEmpty
            ? null
            : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GroupPage(title: title, songs: songs),
                  ),
                ),
        child: SizedBox(
          width: 140,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Icon(icon, size: 56, color: scheme.onSurface),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text('${songs.length} أغنية', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Song>>(
      stream: db.watchAllSongs(),
      builder: (context, snap) => ValueListenableBuilder<String>(
        valueListenable: AppSettings.groupSort,
        builder: (context, by, _) {
          final map = <String, _Group>{};
          for (final s in snap.data ?? const <Song>[]) {
            final parts = s.folder.split('/').where((p) => p.isNotEmpty).toList();
            final name = parts.isEmpty ? 'غير معروف' : parts.last;
            final parent = parts.length >= 2 ? parts[parts.length - 2] : '';
            map.putIfAbsent(s.folder, () => _Group(name, parent, s.folder)).songs.add(s);
          }
          final groups = map.values.toList()..sort((a, b) => a.name.compareTo(b.name));
          for (final g in groups) {
            if (g.path.isEmpty) continue;
            g.subFolders = groups.where((o) => o != g && o.path.startsWith('${g.path}/')).length;
          }
          _sortGroups(groups, by);
          return Column(
            children: [
              SortRow(
                options: _groupSortOptions,
                value: by,
                onSelected: AppSettings.setGroupSort,
                trailing: [
                  Text('${groups.length} مجلد', style: Theme.of(context).textTheme.bodySmall),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (_) => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: const RouteSettings(name: '/settings/folders'),
                        builder: (_) => const FoldersSettingsPage(),
                      ),
                    ),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'hide', child: Text('إخفاء المجلدات')),
                    ],
                  ),
                ],
              ),
              Expanded(
                child: _GroupList(
                  groups: groups,
                  icon: Icons.folder_outlined,
                  rail: by == 'name',
                  emptyText: 'مفيش مجلدات ظاهرة. من النقط التلاتة تقدر تظهرها.',
                  metaOf: (g) => g.subFolders > 0
                      ? '${g.subFolders} مجلد | ${g.songs.length} أغنية'
                      : '${g.songs.length} أغنية',
                  header: SizedBox(
                    height: 196,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsetsDirectional.fromSTEB(Gap.page, 12, 8, 8),
                      children: [
                        StreamBuilder<List<Song>>(
                          stream: db.watchRecentSongs(),
                          builder: (c, r) => _card(
                            c,
                            'أضيفت مؤخراً',
                            r.data ?? const <Song>[],
                            Icons.schedule_rounded,
                          ),
                        ),
                        StreamBuilder<List<SongCount>>(
                          stream: db.watchMostPlayed(),
                          builder: (c, r) => _card(
                            c,
                            'الأكثر تشغيلاً',
                            (r.data ?? const <SongCount>[]).map((e) => e.song).toList(),
                            Icons.trending_up_rounded,
                          ),
                        ),
                      ],
                    ),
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
    this.rail = false,
    this.header,
    this.emptyText = 'مفيش حاجة لسه',
  });

  final List<_Group> groups;
  final IconData icon;
  final String Function(_Group g) metaOf;
  final bool rail;
  final Widget? header;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = groups.isEmpty
        ? Center(child: Text(emptyText))
        : IndexedListView(
            count: groups.length,
            showRail: rail,
            nameOf: (i) => groups[i].name,
            itemBuilder: (context, i) {
              final g = groups[i];
              return Container(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(start: Gap.page, end: 12),
                  leading: ArtTile(child: Icon(icon, color: scheme.onSurface)),
                  title: Text(
                    g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(metaOf(g), maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => GroupPage(title: g.name, songs: g.songs),
                    ),
                  ),
                ),
              );
            },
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
            tooltip: 'تشغيل الكل',
            icon: const Icon(Icons.play_arrow_rounded),
            onPressed: () => playFrom(context, songs, 0),
          ),
        ],
      ),
      body: SongList(songs: songs, rail: false),
    );
  }
}

/// Albums as big covers, two per row.
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.groups});

  final List<_Group> groups;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const Center(child: Text('مفيش حاجة لسه'));
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(Gap.page, 8, Gap.page, 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 18,
        crossAxisSpacing: 16,
        childAspectRatio: 0.80,
      ),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final g = groups[i];
        return InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => GroupPage(title: g.name, songs: g.songs),
            ),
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
                    artworkBorder: BorderRadius.circular(28),
                    nullArtworkWidget: Container(
                      width: c.maxWidth,
                      height: c.maxHeight,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Icon(Icons.music_note_rounded, size: 56, color: scheme.onSurface),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                g.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                '${g.subtitle} | ${g.songs.length} أغنية',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}
