import 'package:flutter/material.dart';

import '../data/database.dart';
import '../data/queries.dart';
import '../main.dart';
import 'lyrics_edit_page.dart';
import 'lyrics_page.dart';
import 'song_picker_page.dart';

/// Songs that have saved lyrics, plus the button to add lyrics by hand.
class LyricsTab extends StatelessWidget {
  const LyricsTab({super.key});

  Future<void> _add(BuildContext context) async {
    final song = await Navigator.of(context).push<Song>(
      MaterialPageRoute<Song>(builder: (_) => const SongPickerPage()),
    );
    if (song == null || !context.mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => LyricsEditPage(song: song)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => _add(context),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('إضافة كلمات بنفسك'),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Song>>(
            stream: db.watchSongsWithLyrics(),
            builder: (context, snap) {
              final songs = snap.data ?? const <Song>[];
              if (songs.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'مفيش كلمات محفوظة لسه. افتح أي أغنية واختار "الكلمات"، أو اضغط "إضافة كلمات بنفسك".',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.builder(
                itemCount: songs.length,
                itemExtent: 68,
                itemBuilder: (context, i) => ListTile(
                  leading: const Icon(Icons.lyrics_rounded),
                  title: Text(songs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    songs[i].artist.isEmpty ? 'فنان غير معروف' : songs[i].artist,
                    maxLines: 1,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => LyricsPage(song: songs[i])),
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
