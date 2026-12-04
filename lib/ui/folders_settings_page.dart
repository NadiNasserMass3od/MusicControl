import 'package:flutter/material.dart';
import '../core/i18n.dart';
import 'design.dart';

import '../core/settings.dart';
import '../data/queries.dart';
import '../main.dart';
import 'library_tabs.dart' show treeRootOfPaths;

/// Choose which folders show.
///
/// Tree view goes down one level at a time from the storage root: tap a folder
/// to see what is inside it. A folder's switch hides that folder and
/// everything under it.
/// Flat view lists only the folders that hold songs, in one list; a folder's
/// switch hides the songs sitting directly in it, nothing deeper.
class FoldersSettingsPage extends StatefulWidget {
  const FoldersSettingsPage({super.key});

  @override
  State<FoldersSettingsPage> createState() => _FoldersSettingsPageState();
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

/// One row: the folder, how many songs sit under it, whether its own switch is
/// on, whether a folder above it is hiding it, and whether it can be opened.
class _Row {
  const _Row(this.path, this.name, this.count, this.on, this.below, this.canOpen);
  final String path;
  final String name;
  final int count;
  final bool on;
  final bool below;
  final bool canOpen;
}

class _FoldersSettingsPageState extends State<FoldersSettingsPage> {
  late Future<List<FolderInfo>> _folders = db.allFolders();

  /// The folders opened in tree view, from the root down.
  final List<String> _open = <String>[];

  Future<void> _apply() async {
    await db.applyHiddenFolders(
      AppSettings.hiddenFolders.value,
      AppSettings.hiddenFoldersFlat.value,
    );
    if (mounted) setState(() => _folders = db.allFolders());
  }

  Future<void> _toggleTree(String path, bool visible) async {
    await AppSettings.setFolderHidden(path, !visible);
    await _apply();
  }

  Future<void> _toggleFlat(String path, bool visible) async {
    await AppSettings.setFolderHiddenExact(path, !visible);
    await _apply();
  }

  /// Every folder that holds songs, plus the folders above them so the tree
  /// has a trunk, with the number of songs directly in each one.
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

  /// One level of the tree: what sits directly in the open folder.
  List<_Row> _treeRows(Map<String, _HideNode> nodes, String root, Set<String> hidden) {
    final level = _open.isEmpty ? null : _open.last;
    final paths = <String>[];
    for (final p in nodes.keys) {
      if (level == null) {
        if (_parentOf(p) == root || !nodes.containsKey(_parentOf(p))) paths.add(p);
      } else if (_parentOf(p) == level) {
        paths.add(p);
      }
    }
    paths.sort((a, b) => _nameOf(a).toLowerCase().compareTo(_nameOf(b).toLowerCase()));
    return [
      for (final p in paths)
        _Row(
          p,
          _nameOf(p),
          _total(nodes, p),
          !hidden.contains(p),
          hidden.any((h) => p.startsWith('$h/')),
          nodes[p]!.kids.isNotEmpty,
        ),
    ];
  }

  /// Flat view: only folders that hold songs, each switch for its own songs.
  List<_Row> _flatRows(List<FolderInfo> all, Set<String> tree, Set<String> flat) {
    final rows = [
      for (final f in all)
        _Row(
          f.path,
          _nameOf(f.path),
          f.count,
          !flat.contains(f.path),
          tree.any((h) => f.path == h || f.path.startsWith('$h/')),
          false,
        ),
    ];
    rows.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _open.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _open.isNotEmpty) setState(() => _open.removeLast());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_open.isEmpty ? tr('إخفاء المجلدات') : _nameOf(_open.last)),
        ),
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
            if (_open.isNotEmpty && !nodes.containsKey(_open.last)) _open.clear();
            return ValueListenableBuilder<bool>(
              valueListenable: AppSettings.foldersTree,
              builder: (context, tree, _) => ValueListenableBuilder<Set<String>>(
                valueListenable: AppSettings.hiddenFolders,
                builder: (context, hiddenTree, _) =>
                    ValueListenableBuilder<Set<String>>(
                  valueListenable: AppSettings.hiddenFoldersFlat,
                  builder: (context, hiddenFlat, _) {
                    final rows = tree
                        ? _treeRows(nodes, root, hiddenTree)
                        : _flatRows(all, hiddenTree, hiddenFlat);
                    if (rows.isEmpty) {
                      return const EmptyState(
                        icon: Icons.folder_open_rounded,
                        text: 'مفيش مجلدات جوه المجلد ده',
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        final locked = row.below;
                        final on = row.on && !locked;
                        return RowDivider(
                          start: 16,
                          child: ListTile(
                            contentPadding:
                                const EdgeInsetsDirectional.only(start: 16, end: 8),
                            leading: Icon(
                              on ? Icons.folder_outlined : Icons.visibility_off_outlined,
                              color: locked
                                  ? Theme.of(context).disabledColor
                                  : null,
                            ),
                            title: Text(
                              row.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: locked
                                  ? TextStyle(color: Theme.of(context).disabledColor)
                                  : null,
                            ),
                            subtitle: Text(
                              locked
                                  ? tr('مخفي مع المجلد اللي فوقه')
                                  : tr('${row.count} أغنية'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Switch(
                              value: on,
                              onChanged: locked
                                  ? null
                                  : (v) => tree
                                      ? _toggleTree(row.path, v)
                                      : _toggleFlat(row.path, v),
                            ),
                            onTap: row.canOpen
                                ? () => setState(() => _open.add(row.path))
                                : null,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
