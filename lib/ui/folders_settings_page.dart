import 'package:flutter/material.dart';
import '../core/i18n.dart';

import '../core/settings.dart';
import '../data/queries.dart';
import '../main.dart';

/// Choose which folders show in the app. A hidden folder's songs disappear
/// from every list and from search.
class FoldersSettingsPage extends StatefulWidget {
  const FoldersSettingsPage({super.key});

  @override
  State<FoldersSettingsPage> createState() => _FoldersSettingsPageState();
}

class _FoldersSettingsPageState extends State<FoldersSettingsPage> {
  late Future<List<FolderInfo>> _folders = db.allFolders();

  Future<void> _toggle(FolderInfo f, bool visible) async {
    await AppSettings.setFolderHidden(f.path, !visible);
    await db.applyHiddenFolders(AppSettings.hiddenFolders.value);
    if (mounted) setState(() => _folders = db.allFolders());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('المجلدات'))),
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
              return SwitchListTile(
                secondary: Icon(Icons.folder_outlined),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  tr('${f.count} أغنية • ${f.path}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: !f.hidden,
                onChanged: (v) => _toggle(f, v),
              );
            },
          );
        },
      ),
    );
  }
}
