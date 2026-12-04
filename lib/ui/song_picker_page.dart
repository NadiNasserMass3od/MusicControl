import 'dart:async';
import '../core/i18n.dart';

import 'package:flutter/material.dart';

import '../core/arabic_normalizer.dart';
import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';

/// Pick one song from the library. Pops with the chosen [Song].
class SongPickerPage extends StatefulWidget {
  const SongPickerPage({super.key});

  @override
  State<SongPickerPage> createState() => _SongPickerPageState();
}

class _SongPickerPageState extends State<SongPickerPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Song> _songs = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: 250), () async {
      final fts = buildFtsQuery(text);
      final ids = fts == null ? <int>[] : await db.searchSongIds(fts);
      final songs = await db.songsByIds(ids.take(60).toList());
      if (mounted) setState(() => _songs = songs);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('اختار الأغنية'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: TextField(
              controller: _controller,
              autofocus: true,
              onChanged: _changed,
              decoration: InputDecoration(
                hintText: tr('ابحث عن الأغنية'),
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _songs.length,
              itemBuilder: (context, i) => ListTile(
                title: Text(_songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  _songs[i].artist.isEmpty ? tr('فنان غير معروف') : _songs[i].artist,
                  maxLines: 1,
                ),
                onTap: () => Navigator.of(context).pop(_songs[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
