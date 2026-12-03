import 'dart:async';
import '../core/i18n.dart';

import 'package:flutter/material.dart';

import '../core/arabic_normalizer.dart';
import '../core/settings.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';
import 'widgets.dart' show SearchScope;

class _Hits {
  const _Hits(this.songs, this.lyricSongs, this.snippets);
  final List<Song> songs;
  final List<Song> lyricSongs;
  final Map<int, String> snippets;
}

enum _Scope { all, songs, lyrics }

List<int> _merge(List<int> first, List<int> second) {
  final seen = <int>{};
  return [
    for (final id in [...first, ...second])
      if (seen.add(id)) id,
  ];
}

/// Search over title, artist, album and file/folder name, and over the saved
/// lyrics. The query and the stored text go through the same Arabic
/// normalisation. A hit can be a whole phrase anywhere in the text (also
/// inside a word) or all the typed words as word starts.
class SearchTab extends StatefulWidget {
  const SearchTab({super.key, this.autofocus = false, this.scope});

  final bool autofocus;
  final SearchScope? scope;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  Future<_Hits>? _future;
  _Scope _scope = _Scope.all;
  late bool _inScope = widget.scope != null;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: 250), _run);
  }

  void _run() {
    if (!mounted) return;
    setState(() => _future = _search(_controller.text, AppSettings.searchLyrics.value));
  }

  Future<_Hits> _search(String text, bool lyrics) async {
    final nq = normalizeArabic(text);
    final fts = buildFtsQuery(text);
    if (nq.isEmpty || fts == null) return _Hits([], [], {});
    // Songs: phrase anywhere first, then every word as a word start.
    final metaIds = _merge(await db.metaPhraseIds(nq), await db.searchSongIds(fts));
    final metaSet = metaIds.toSet();
    var lyricIds = <int>[];
    if (lyrics) {
      lyricIds = _merge(await db.lyricsPhraseIds(nq), await db.searchLyricsSongIds(fts))
          .where((i) => !metaSet.contains(i))
          .toList();
    }
    final songs = await db.songsByIds(metaIds.take(300).toList());
    final lyricSongs = await db.songsByIds(lyricIds.take(300).toList());
    // The matching line of each lyrics hit, shown under the title.
    final snippets = <int, String>{};
    final words = nq.split(' ');
    for (final s in lyricSongs.take(60)) {
      final row = await db.getLyrics(s.id);
      if (row == null) continue;
      String? best;
      for (final line in row.plain.split('\n')) {
        final n = normalizeArabic(line);
        if (n.contains(nq) || words.every(n.contains)) {
          best = line.trim();
          break;
        }
      }
      if (best != null) snippets[s.id] = best;
    }
    return _Hits(songs, lyricSongs, snippets);
  }

  Widget _chip(String label, _Scope scope) {
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _scope == scope,
        onSelected: (_) => setState(() => _scope = scope),
      ),
    );
  }

  Widget _header(String text) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
        child: Text(
          text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );

  Widget _results(_Hits hits) {
    final showSongs = _scope != _Scope.lyrics;
    final showLyrics = _scope != _Scope.songs;
    final ids = _inScope ? widget.scope?.ids : null;
    bool keep(Song s) => ids == null || ids.contains(s.id);
    final songs = showSongs ? hits.songs.where(keep).toList() : <Song>[];
    final lyricSongs = showLyrics ? hits.lyricSongs.where(keep).toList() : <Song>[];
    if (songs.isEmpty && lyricSongs.isEmpty) {
      return Center(child: Text(tr('مفيش نتايج')));
    }
    final items = <Widget>[];
    if (songs.isNotEmpty) {
      items.add(_header(tr('الأغاني (${songs.length})')));
      for (var i = 0; i < songs.length; i++) {
        items.add(
          SongTile(song: songs[i], onTap: () => playFrom(context, songs, i)),
        );
      }
    }
    if (lyricSongs.isNotEmpty) {
      items.add(_header(tr('في الكلمات (${lyricSongs.length})')));
      for (var i = 0; i < lyricSongs.length; i++) {
        items.add(
          SongTile(
            song: lyricSongs[i],
            subtitleText: hits.snippets[lyricSongs[i].id],
            onTap: () => playFrom(context, lyricSongs, i),
          ),
        );
      }
    }
    return ListView(children: items);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _controller,
            autofocus: widget.autofocus,
            onChanged: (_) => _changed(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('ابحث بالاسم أو الفنان أو كلمات الأغنية'),
              prefixIcon: Icon(Icons.search_rounded),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(Icons.clear_rounded),
                      onPressed: () {
                        _controller.clear();
                        _run();
                      },
                    ),
            ),
          ),
        ),
        if (widget.scope != null)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    avatar: Icon(Icons.folder_outlined, size: 16),
                    label: Text(widget.scope!.name, overflow: TextOverflow.ellipsis),
                    selected: _inScope,
                    onSelected: (_) => setState(() => _inScope = true),
                  ),
                ),
                ChoiceChip(
                  avatar: Icon(Icons.library_music_outlined, size: 16),
                  label: Text(tr('كل المكتبة')),
                  selected: !_inScope,
                  onSelected: (_) => setState(() => _inScope = false),
                ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              _chip(tr('الكل'), _Scope.all),
              _chip(tr('الأغاني'), _Scope.songs),
              _chip(tr('الكلمات'), _Scope.lyrics),
            ],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: AppSettings.searchLyrics,
          builder: (context, on, _) => StreamBuilder<int>(
            stream: db.watchLyricsCount(),
            builder: (context, snap) {
              final count = snap.data ?? 0;
              final String note;
              if (!on) {
                note = tr('البحث في الكلمات مقفول من الإعدادات');
              } else if (count == 0) {
                note = tr('لسه مفيش كلمات محفوظة. الكلمات اللي على الموبايل بتتضاف تلقائي.');
              } else {
                note = tr('بيدور كمان في كلمات $count أغنية');
              }
              return Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(
                  children: [
                    Icon(Icons.lyrics_outlined, size: 16),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(note, style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Expanded(
          child: _future == null
              ? Center(child: Text(tr('اكتب أي كلمة من اسم الأغنية أو من كلماتها')))
              : FutureBuilder<_Hits>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(child: Text(tr('خطأ في البحث: ${snap.error}')));
                    }
                    if (!snap.hasData) {
                      return Center(child: CircularProgressIndicator());
                    }
                    return _results(snap.data!);
                  },
                ),
        ),
      ],
    );
  }
}
