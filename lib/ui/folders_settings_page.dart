import 'package:flutter/material.dart';
import '../core/i18n.dart';

import '../core/settings.dart';
import '../data/queries.dart';
import '../main.dart';
import 'library_tabs.dart' show treeRootOfPaths;

/// Choose which folders show, at the level the user is looking at: the folders
/// in front of him now, not every folder on the phone. A hidden folder and
/// everything under it disappear from every list and from search.
class FoldersSettingsPage extends StatefulWidget {
  const FoldersSettingsPage({super.key, this.levelPath});

  /// The folder in front of the user. Null means the storage root.
  final String? levelPath;

  @override
  State<FoldersSettingsPage> createState() => _FoldersSettingsPageState();
}

class _FoldersSettingsPageState extends State<FoldersSettingsPage> {
  late Future<List<FolderInfo>> _folders = _load();

  Future<List<FolderInfo>> _load() async {
    var root = widget.levelPath;
    if (root == null || root.isEmpty) {
      root = treeRootOfPaths(await db.folderPaths());
    }
    return db.foldersUnder(root);
  }

  Future<void> _toggle(FolderInfo f, bool visible) async {
    await AppSettings.setFolderHidden(f.path, !visible);
    await db.applyHiddenFolders(AppSettings.hiddenFolders.value);
    if (mounted) setState(() => _folders = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('إخفاء المجلدات'))),
      body: FutureBuilder<List<FolderInfo>>(
        future: _folders,
        builder: (context, snap) {
          if (!snap.hasData) return Center(child: CircularProgressIndicator());
          final folders = snap.data!;
          if (folders.isEmpty) {
            return Center(child: Text(tr('مفيش مجلدات لسه. حدّث المكتبة الأول.')));
          }
          return ListView.builder(
            padding: EdgeInsets.only(bottom: 24),
            itemCount: folders.length,
            itemBuilder: (context, i) {
              final f = folders[i];
              final hidden = AppSettings.hiddenFolders.value.contains(f.path);
              return SwitchListTile(
                secondary: Icon(Icons.folder_outlined),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  tr('${f.count} أغنية'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: !hidden,
                onChanged: (v) => _toggle(f, v),
              );
            },
          );
        },
      ),
    );
  }
}
