import 'package:flutter/material.dart';
import '../core/i18n.dart';
import 'design.dart';

import '../core/settings.dart';
import '../data/queries.dart';
import '../main.dart';
import 'library_tabs.dart' show treeRootOfPaths;

/// Choose which folders show. It follows the folders view: in tree view it
/// lists the folders as a tree with every subfolder under its parent, and in
/// flat view it lists them all in one list. A hidden folder and everything
/// under it disappear from every list and from search.
class FoldersSettingsPage extends StatefulWidget {
  const FoldersSettingsPage({super.key});

  @override
  State<FoldersSettingsPage> createState() => _FoldersSettingsPageState();
}

/// One folder in the list, with how deep it sits when the tree is showing.
class _HideRow {
  const _HideRow(this.path, this.name, this.count, this.depth);
  final String path;
  final String name;
  final int count;
  final int depth;
}

class _HideNode {
  _HideNode(this.path);
  final String path;
  int direct = 0;
  final List<String> kids = <String>[];
}

String _parentOf(String path) {
  final i = path.lastIndexOf('/');
  return i <= 0 ? '' : path.substring(0, i);
}

String _nameOf(String path) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? path : parts.last;
}

class _FoldersSettingsPageState extends State<FoldersSettingsPage> {
  late Future<List<FolderInfo>> _folders = db.allFolders();

  Future<void> _toggle(String path, bool visible) async {
    await AppSettings.setFolderHidden(path, !visible);
    await db.applyHiddenFolders(AppSettings.hiddenFolders.value);
    if (mounted) setState(() => _folders = db.allFolders());
  }

  /// Every folder that holds songs, plus the folders above them so the tree
  /// has a trunk, with the number of songs in each one and below it.
  Map<String, _HideNode> _nodes(List<FolderInfo> all) {
    final root = treeRootOfPaths([for (final f in all) f.path]);
    final nodes = <String, _HideNode>{};
    _HideNode nodeOf(String p) => nodes.putIfAbsent(p, () => _HideNode(p));
    for (final f in all) {
      nodeOf(f.path).direct += f.count;
    }
    for (final p in nodes.keys.toList()) {
      var cur = p;
      while (true) {
        final parent = _parentOf(cur);
        if (parent.isEmpty || parent.length < root.length) break;
        final pn = nodeOf(parent);
        if (!pn.kids.contains(cur)) pn.kids.add(cur);
        if (parent == root) break;
        cur = parent;
      }
    }
    nodes.removeWhere((p, _) => p == root);
    return nodes;
  }

  int _total(Map<String, _HideNode> nodes, String path) {
    final n = nodes[path];
    if (n == null) return 0;
    var total = n.direct;
    for (final kid in n.kids) {
      total += _total(nodes, kid);
    }
    return total;
  }

  List<_HideRow> _treeRows(Map<String, _HideNode> nodes, String root) {
    final rows = <_HideRow>[];
    void walk(String path, int depth) {
      rows.add(_HideRow(path, _nameOf(path), _total(nodes, path), depth));
      final kids = [...nodes[path]!.kids]..sort();
      for (final kid in kids) {
        walk(kid, depth + 1);
      }
    }

    final tops = [
      for (final p in nodes.keys)
        if (_parentOf(p) == root || !nodes.containsKey(_parentOf(p))) p,
    ]..sort();
    for (final p in tops) {
      walk(p, 0);
    }
    return rows;
  }

  List<_HideRow> _flatRows(Map<String, _HideNode> nodes) {
    final paths = nodes.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [
      for (final p in paths) _HideRow(p, _nameOf(p), _total(nodes, p), 0),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('إخفاء المجلدات'))),
      body: FutureBuilder<List<FolderInfo>>(
        future: _folders,
        builder: (context, snap) {
          if (!snap.hasData) return Center(child: CircularProgressIndicator());
          final all = snap.data!;
          if (all.isEmpty) {
            return const EmptyState(
              icon: Icons.folder_off_outlined,
              text: 'مفيش مجلدات لسه. حدّث المكتبة الأول.',
            );
          }
          final root = treeRootOfPaths([for (final f in all) f.path]);
          final nodes = _nodes(all);
          return ValueListenableBuilder<bool>(
            valueListenable: AppSettings.foldersTree,
            builder: (context, tree, _) => ValueListenableBuilder<Set<String>>(
              valueListenable: AppSettings.hiddenFolders,
              builder: (context, hidden, _) {
                final rows = tree ? _treeRows(nodes, root) : _flatRows(nodes);
                return ListView.builder(
                  padding: EdgeInsets.only(bottom: 24),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    final on = !hidden.contains(row.path);
                    final above = hidden.any((h) => row.path.startsWith('$h/'));
                    return SwitchListTile(
                      contentPadding: EdgeInsetsDirectional.only(
                        start: 16 + row.depth * 20,
                        end: 16,
                      ),
                      secondary: Icon(
                        above || !on
                            ? Icons.visibility_off_outlined
                            : Icons.folder_outlined,
                      ),
                      title: Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: above ? TextStyle(color: Theme.of(context).disabledColor) : null,
                      ),
                      subtitle: Text(
                        above
                            ? tr('مخفي مع المجلد اللي فوقه')
                            : tr('${row.count} أغنية'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: on && !above,
                      onChanged: above ? null : (v) => _toggle(row.path, v),
                    );
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}
