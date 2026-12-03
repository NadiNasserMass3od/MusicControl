import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';

import '../data/database.dart';
import '../main.dart';

String formatDuration(int ms) {
  final total = ms ~/ 1000;
  final m = total ~/ 60;
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Starts playing [songs] from [index] and shows an error if it fails.
Future<void> playFrom(BuildContext context, List<Song> songs, int index) async {
  try {
    await ensureAudio();
    await audioHandler.playQueue(songs, index);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تشغيل الأغنية: $e')),
      );
    }
  }
}

/// All songs, sorted by title. Playback is wired in stage 3.
class SongsTab extends StatelessWidget {
  const SongsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final query = db.select(db.songs)..orderBy([(t) => OrderingTerm.asc(t.titleN)]);
    return StreamBuilder<List<Song>>(
      stream: query.watch(),
      builder: (context, snap) {
        final songs = snap.data ?? const <Song>[];
        if (songs.isEmpty) {
          return const Center(child: Text('مفيش أغاني لسه'));
        }
        return ListView.builder(
          itemCount: songs.length,
          itemBuilder: (context, i) => SongTile(
            song: songs[i],
            onTap: () => playFrom(context, songs, i),
          ),
        );
      },
    );
  }
}

class SongTile extends StatelessWidget {
  const SongTile({super.key, required this.song, this.onTap});

  final Song song;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: const Icon(Icons.music_note),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        song.artist.isEmpty ? 'فنان غير معروف' : song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(formatDuration(song.durationMs)),
    );
  }
}
