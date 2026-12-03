import 'dart:async';

import 'package:flutter/material.dart';

import '../core/arabic_normalizer.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';

class _Hits {
  const _Hits(this.songs, this.lyricOnly);
  final List<Song> songs;
  final Set<int> lyricOnly;
}

/// Search over title, artist, album and file/folder name, and optionally
/// lyrics. Words and the query go through the same Arabic normalisation.
class SearchTab extends StatefulWidget {
  const SearchTab({super.key});

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  bool _inLyrics = false;
  Future<_Hits>? _future;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _run);
  }

  void _run() {
    if (!mounted) return;
    setState(() => _future = _search(_controller.text, _inLyrics));
  }

  Future<_Hits> _search(String text, bool lyrics) async {
    final fts = buildFtsQuery(text);
    if (fts == null) return const _Hits([], {});
    final meta = await db.searchSongIds(fts);
    final inLyrics = lyrics ? await db.searchLyricsSongIds(fts) : <int>[];
    final metaSet = meta.toSet();
    final lyricOnly = inLyrics.where((i) => !metaSet.contains(i)).toList();
    final songs = await db.songsByIds([...meta, ...lyricOnly]);
    return _Hits(songs, lyricOnly.toSet());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            controller: _controller,
            onChanged: (_) => _changed(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو الفنان أو الألبوم',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _controller.clear();
                        _run();
                      },
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        StreamBuilder<int>(
          stream: db.watchLyricsCount(),
          builder: (context, snap) {
            final count = snap.data ?? 0;
            return SwitchListTile(
              title: const Text('ابحث في كلمات الأغاني كمان'),
              subtitle: Text(
                count == 0
                    ? 'مفيش كلمات محفوظة لسه. افتح "الكلمات" لأي أغنية الأول.'
                    : 'كلمات محفوظة لـ $count أغنية',
              ),
              value: _inLyrics && count > 0,
              onChanged: count == 0
                  ? null
                  : (v) {
                      _inLyrics = v;
                      _run();
                    },
            );
          },
        ),
        Expanded(
          child: _future == null
              ? const Center(child: Text('اكتب كلمة للبحث'))
              : FutureBuilder<_Hits>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(child: Text('خطأ في البحث: ${snap.error}'));
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final hits = snap.data!;
                    if (hits.songs.isEmpty) {
                      return const Center(child: Text('مفيش نتايج'));
                    }
                    return ListView.builder(
                      itemCount: hits.songs.length,
                      itemExtent: 64,
                      itemBuilder: (context, i) => SongTile(
                        song: hits.songs[i],
                        trailingText: hits.lyricOnly.contains(hits.songs[i].id)
                            ? 'في الكلمات'
                            : null,
                        onTap: () => playFrom(context, hits.songs, i),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
