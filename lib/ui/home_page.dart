import 'dart:async';
import '../core/i18n.dart';
import 'design.dart';

import 'package:flutter/material.dart';

import '../core/settings.dart';
import '../data/library_scanner.dart';
import '../data/lyrics_indexer.dart';
import '../main.dart';
import 'mini_player.dart';
import 'library_tabs.dart';
import 'playlists_tab.dart';
import 'lyrics_tab.dart';
import 'search_tab.dart';
import 'widgets.dart';
import 'settings_page.dart';
import 'songs_tab.dart';
import 'folders_settings_page.dart';
import '../data/queries.dart';
import 'song_tile.dart' show playFrom;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final LibraryScanner _scanner = LibraryScanner(db);
  bool? _allowed;
  // While the system permission dialog is open the plugin must not get any
  // other call: it keeps one global reply slot and would answer the wrong one.
  bool _requesting = false;
  bool _scanning = false;
  bool _askedBefore = false;
  bool _blocked = false;

  static Widget _tabBody(String key) => switch (key) {
        'favorites' => FavoritesTab(),
        'songs' => SongsTab(),
        'albums' => AlbumsTab(),
        'artists' => ArtistsTab(),
        'playlists' => PlaylistsTab(),
        'folders' => FoldersTab(),
        'lyrics' => LyricsTab(),
        'mostPlayed' => MostPlayedTab(),
        'recent' => RecentTab(),
        _ => SearchTab(),
      };

  void _openSearch() {
    final scope = searchScope.value;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(tr('بحث'))),
          body: SearchTab(autofocus: true, scope: scope),
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/settings'),
        builder: (_) => SettingsPage(),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAndScan();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the settings page (or after the permission was
  // revoked while the app was in the background): check again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_requesting) _checkAndScan();
  }

  /// Checks the permission (instant), shows the stored library right away,
  /// then scans in the background. Nothing touches the media plugin before the
  /// permission is granted.
  Future<void> _checkAndScan() async {
    if (_requesting) return;
    try {
      final ok = await _scanner.hasPermission();
      if (!mounted) return;
      setState(() => _allowed = ok);
      if (ok) unawaited(_rescan());
    } catch (e, s) {
      reportFatal(e, s, tr('فحص الإذن'));
    }
  }

  Future<void> _ask() async {
    if (_requesting) return;
    _requesting = true;
    var ok = false;
    try {
      await _scanner.requestPermission();
    } catch (e, s) {
      _requesting = false;
      reportFatal(e, s, tr('طلب الإذن'));
      return;
    }
    _requesting = false;
    try {
      ok = await _scanner.hasPermission();
      final blocked = ok ? false : await _scanner.isBlockedForever();
      if (!mounted) return;
      setState(() {
        _allowed = ok;
        _askedBefore = true;
        _blocked = blocked;
      });
      if (ok) unawaited(_rescan());
    } catch (e, s) {
      reportFatal(e, s, tr('فحص الإذن'));
    }
  }

  Future<void> _rescan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      await _scanner.scan();
      unawaited(LyricsIndexer.run());
    } on PermissionLostException {
      // Permission was taken away: go back to the permission screen.
      if (mounted) setState(() => _allowed = false);
    } catch (e, s) {
      reportFatal(e, s, tr('مسح المكتبة'));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Widget _permissionScreen() {
    final String message;
    if (_blocked) {
      message = tr('الإذن اتقفل من إعدادات الأندرويد. افتح الإعدادات، ادخل على "الأذونات" وفعّل إذن الموسيقى والصوت، وارجع للتطبيق.');
    } else if (_askedBefore) {
      message = tr('من غير الإذن التطبيق مش هيعرف يعرض أغانيك. اضغط "اسمح بالوصول" وجرب تاني، أو فعّله من الإعدادات.');
    } else {
      message = tr('التطبيق محتاج إذن قراءة الأغاني اللي على موبايلك عشان يعرضها. أندرويد هيسأل عن "الموسيقى والصوت" وعن "الصور والفيديو" كمان، اسمح بالاتنين (التطبيق مش بيقرا صورك، ده شرط من مكتبة قراءة الأغاني).');
    }
    return Scaffold(
      body: SafeArea(
        child: EmptyState(
          icon: Icons.library_music_rounded,
          text: message,
          action: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_blocked)
                FilledButton(
                  onPressed: _ask,
                  child: Text(tr('اسمح بالوصول')),
                ),
              if (_blocked || _askedBefore) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _scanner.openSettings,
                  child: Text(tr('فتح إعدادات التطبيق')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  AppBar _mainBar(BuildContext context, List<TabDef> tabs) {
    final scheme = Theme.of(context).colorScheme;
    return AppBar(
      title: Text(tr('مشغل الموسيقى')),
      actions: [
        IconButton(
          tooltip: tr('بحث'),
          icon: Icon(Icons.search_outlined),
          onPressed: _openSearch,
        ),
        _TabMenu(
          tabs: tabs,
          onRefresh: _rescan,
          onSettings: _openSettings,
          onHideFolders: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: RouteSettings(name: '/settings/folders'),
              builder: (_) => const FoldersSettingsPage(),
            ),
          ),
        ),
      ],
      bottom: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.label,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(width: 3, color: scheme.primary),
          insets: const EdgeInsets.symmetric(horizontal: 2),
          borderRadius: const BorderRadius.all(Radius.circular(3)),
        ),
        labelPadding: EdgeInsets.symmetric(horizontal: 12),
        labelStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        unselectedLabelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        unselectedLabelColor: scheme.onSurfaceVariant,
        tabs: [for (final t in tabs) Tab(text: t.title, height: 48)],
      ),
    );
  }

  /// While rows are picked this takes over the whole top bar: close, how many,
  /// pick all, play, and the rest of the actions.
  AppBar _selectionBar(BuildContext context) {
    return selectionAppBar(context, actions: [
      selectionSelectAll(context),
      IconButton(
        tooltip: tr('تشغيل المحدد'),
        icon: const Icon(Icons.play_arrow_rounded, size: 30),
        onPressed: () => playSelection(context),
      ),
      PopupMenuButton<String>(
        tooltip: tr('المزيد'),
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (v) => runSelectionAction(context, v),
        itemBuilder: (_) => selectionMenu(),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed == null) {
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_allowed == false) return _permissionScreen();
    return ValueListenableBuilder<List<String>>(
      valueListenable: AppSettings.tabOrder,
      builder: (context, _, __) => ValueListenableBuilder<Set<String>>(
        valueListenable: AppSettings.hiddenTabs,
        builder: (context, _, __) {
          final tabs = AppSettings.visibleTabs;
          final scheme = Theme.of(context).colorScheme;
          return ValueListenableBuilder<int>(
            valueListenable: selectionTick,
            builder: (context, _, __) => SelectionBackGuard(
              child: DefaultTabController(
              key: ValueKey(tabs.map((t) => t.key).join(',')),
              length: tabs.length,
              child: Scaffold(
                appBar: _mainBar(context, tabs),
                bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
                body: Column(
                  children: [
                    _Notices(),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(D.sheet),
                          boxShadow: softShadow(scheme),
                        ),
                        child: Material(
                        color: scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(D.sheet),
                        clipBehavior: Clip.antiAlias,
                        child: TabBarView(
                          children: [
                            for (final t in tabs)
                              KeyedSubtree(key: ValueKey(t.key), child: _tabBody(t.key)),
                          ],
                        ),
                      ),
                      ),
                    ),
                    SizedBox(height: 8),
                  ],
                ),
              ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The audio service failure, when there is one.
class _Notices extends StatelessWidget {
  const _Notices();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: audioError,
      builder: (context, err, _) => err == null
          ? const SizedBox.shrink()
          : MaterialBanner(
              content: SelectableText(err),
              actions: [
                TextButton(
                  onPressed: () => ensureAudio().catchError((Object _) {}),
                  child: Text(tr('إعادة المحاولة')),
                ),
              ],
            ),
    );
  }
}

/// The one menu with every option for the tab that is showing: sorting, view
/// actions, hide folders, then the app-wide entries.
class _TabMenu extends StatelessWidget {
  const _TabMenu({
    required this.tabs,
    required this.onRefresh,
    required this.onSettings,
    required this.onHideFolders,
  });

  final List<TabDef> tabs;
  final VoidCallback onRefresh;
  final VoidCallback onSettings;
  final VoidCallback onHideFolders;

  PopupMenuEntry<String> _heading(String t) => PopupMenuItem<String>(
        enabled: false,
        height: 32,
        child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );

  PopupMenuEntry<String> _sortItem(String prefix, String key, String label, String current) =>
      PopupMenuItem<String>(
        value: '$prefix:$key',
        child: Row(
          children: [
            Expanded(child: Text(tr(label))),
            if (key == current) Icon(Icons.check_rounded, size: 20),
          ],
        ),
      );

  Future<void> _shuffleAll(BuildContext context) async {
    final all = await db.watchAllSongs().first;
    if (all.isEmpty || !context.mounted) return;
    final list = SongsTab.sorted(all, AppSettings.songSort.value)..shuffle();
    await playFrom(context, list, 0);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = DefaultTabController.of(context);
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final key = tabs[ctrl.index.clamp(0, tabs.length - 1)].key;
        final isSongs = key == 'songs';
        final isGroup = key == 'albums' || key == 'artists' || key == 'folders';
        return PopupMenuButton<String>(
          tooltip: tr('المزيد'),
          icon: Icon(Icons.more_vert_rounded),
          onSelected: (v) {
            if (v.startsWith('song:')) {
              AppSettings.setSongSort(v.substring(5));
            } else if (v.startsWith('group:')) {
              AppSettings.setGroupSort(v.substring(6));
            } else {
              switch (v) {
                case 'shuffle':
                  _shuffleAll(context);
                case 'view':
                  AppSettings.setFoldersTree(!AppSettings.foldersTree.value);
                case 'hide':
                  onHideFolders();
                case 'refresh':
                  onRefresh();
                case 'settings':
                  onSettings();
              }
            }
          },
          itemBuilder: (_) => [
            if (isSongs) ...[
              PopupMenuItem(value: 'shuffle', child: Text(tr('تشغيل عشوائي'))),
              PopupMenuDivider(),
            ],
            if (key == 'folders') ...[
              PopupMenuItem(
                value: 'view',
                child: Text(AppSettings.foldersTree.value
                    ? tr('عرض مسطح')
                    : tr('عرض شجرة')),
              ),
              PopupMenuItem(value: 'hide', child: Text(tr('إخفاء المجلدات'))),
              PopupMenuDivider(),
            ],
            PopupMenuItem(value: 'refresh', child: Text(tr('تحديث المكتبة'))),
            PopupMenuItem(value: 'settings', child: Text(tr('الإعدادات'))),
          ],
        );
      },
    );
  }
}
