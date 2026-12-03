import 'package:flutter/material.dart';
import '../core/i18n.dart';

import '../data/queries.dart';
import '../main.dart';
import 'song_tile.dart';

/// Asks for a playlist name. Returns null when cancelled or empty.
Future<String?> askPlaylistName(BuildContext context, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(initial.isEmpty ? tr('قائمة تشغيل جديدة') : tr('تغيير الاسم')),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: tr('اسم القائمة')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء'))),
        FilledButton(
          onPressed: () {
            final t = controller.text.trim();
            Navigator.pop(ctx, t.isEmpty ? null : t);
          },
          child: Text(tr('حفظ')),
        ),
      ],
    ),
  );
}

/// Bottom sheet to put [songIds] into an existing or a new playlist.
Future<void> showAddToPlaylistSheet(BuildContext context, List<int> songIds) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: StreamBuilder<List<PlaylistInfo>>(
        stream: db.watchPlaylists(),
        builder: (context, snap) {
          final lists = snap.data ?? <PlaylistInfo>[];
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.6,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: Icon(Icons.add_rounded),
                  title: Text(tr('قائمة جديدة')),
                  onTap: () async {
                    final name = await askPlaylistName(sheetContext);
                    if (name == null) return;
                    final id = await db.createPlaylist(name);
                    final n = await db.addSongsToPlaylist(id, songIds);
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                    if (context.mounted) {
                      showMessage(context, tr('اتضافت $n أغنية لـ "$name"'));
                    }
                  },
                ),
                for (final p in lists)
                  ListTile(
                    leading: Icon(Icons.queue_music_rounded),
                    title: Text(p.name),
                    subtitle: Text(tr('${p.count} أغنية')),
                    onTap: () async {
                      final n = await db.addSongsToPlaylist(p.id, songIds);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                      if (context.mounted) {
                        showMessage(
                          context,
                          n == 0 ? tr('الأغنية موجودة في "${p.name}"') : tr('اتضافت لـ "${p.name}"'),
                        );
                      }
                    },
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
