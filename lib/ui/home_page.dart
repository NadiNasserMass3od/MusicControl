import 'dart:async';
import '../core/i18n.dart';

import 'package:flutter/material.dart';

import '../core/breadcrumb.dart';
import '../core/settings.dart';
import '../data/library_scanner.dart';
import '../data/lyrics_indexer.dart';
import '../main.dart';
import 'mini_player.dart';
import 'library_tabs.dart';
import 'playlists_tab.dart';
import 'lyrics_tab.dart';
import 'search_tab.dart';
import 'widgets.dart' show searchScope;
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
      reportFatal(e, s, 'فحص الإذن');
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
      reportFatal(e, s, 'طلب الإذن');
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
      reportFatal(e, s, 'فحص الإذن');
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
      reportFatal(e, s, 'مسح المكتبة');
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
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.library_music_rounded, size: 64),
              SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              SizedBox(height: 16),
              if (!_blocked)
                FilledButton(
                  onPressed: _ask,
                  child: Text(tr('اسمح بالوصول')),
                ),
              if (_blocked || _askedBefore) ...[
                SizedBox(height: 8),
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
          return DefaultTabController(
            key: ValueKey(tabs.map((t) => t.key).join(',')),
            length: tabs.length,
            child: Scaffold(
              appBar: AppBar(
                title: Text(tr('مشغل الموسيقى')),
                actions: [
                  IconButton(
                    tooltip: tr('بحث'),
                    icon: Icon(Icons.search_outlined),
                    onPressed: _openSearch,
                  ),
                  if (_scanning)
                    Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  _TabMenu(
                    tabs: tabs,
                    onRefresh: _rescan,
                    onSettings: _openSettings,
                    onTabs: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: RouteSettings(name: '/settings/tabs'),
                        builder: (_) => TabsSettingsPage(),
                      ),
                    ),
                    onHideFolders: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: RouteSettings(name: '/settings/folders'),
                        builder: (_) => FoldersSettingsPage(),
                      ),
                    ),
                  ),
                ],
                bottom: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelPadding: EdgeInsets.symmetric(horizontal: 12),
                  labelStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  unselectedLabelStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  unselectedLabelColor: scheme.onSurfaceVariant,
                  tabs: [for (final t in tabs) Tab(text: t.title, height: 48)],
                ),
              ),
              bottomNavigationBar: MiniPlayer(),
              body: Column(
                children: [
                  _Notices(),
                  Expanded(
                    child: Material(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(28),
                      clipBehavior: Clip.antiAlias,
                      child: TabBarView(
                        children: [
                          for (final t in tabs)
                            KeyedSubtree(key: ValueKey(t.key), child: _tabBody(t.key)),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Messages at the top: audio service failure, or the step the app was at
/// when the previous run was killed.
class _Notices extends StatefulWidget {
  const _Notices();

  @override
  State<_Notices> createState() => _NoticesState();
}

class _NoticesState extends State<_Notices> {
  bool _hidePrevious = false;

  @override
  Widget build(BuildContext context) {
    final prev = Breadcrumb.unfinishedStep;
    return Column(
      children: [
        ValueListenableBuilder<String?>(
          valueListenable: audioError,
          builder: (context, err, _) => err == null
              ? SizedBox.shrink()
              : MaterialBanner(
                  content: SelectableText(err),
                  actions: [
                    TextButton(
                      onPressed: () => ensureAudio().catchError((Object _) {}),
                      child: Text(tr('إعادة المحاولة')),
                    ),
                  ],
                ),
        ),
        if ((prev != null || Breadcrumb.previousCrash != null) && !_hidePrevious)
          MaterialBanner(
            content: SelectableText(
              tr('المرة اللي فاتت التطبيق اتقفل بعد الخطوة: ') +
                  '$prev${Breadcrumb.previousCrash == null ? '' : '\n\n${Breadcrumb.previousCrash}'}',
            ),
            actions: [
              TextButton(
                onPressed: () => setState(() => _hidePrevious = true),
                child: Text(tr('إخفاء')),
              ),
            ],
          ),
      ],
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
    required this.onTabs,
    required this.onHideFolders,
  });

  final List<TabDef> tabs;
  final VoidCallback onRefresh;
  final VoidCallback onSettings;
  final VoidCallback onTabs;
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
                case 'hide':
                  onHideFolders();
                case 'refresh':
                  onRefresh();
                case 'tabs':
                  onTabs();
                case 'settings':
                  onSettings();
              }
            }
          },
          itemBuilder: (_) => [
            if (isSongs) ...[
              _heading(tr('ترتيب حسب')),
              for (final e in songSortOptions.entries)
                _sortItem('song', e.key, e.value, AppSettings.songSort.value),
              PopupMenuDivider(),
              PopupMenuItem(value: 'shuffle', child: Text('تشغيل عشوائي')),
              PopupMenuDivider(),
            ],
            if (isGroup) ...[
              _heading(tr('ترتيب حسب')),
              for (final e in groupSortOptions.entries)
                _sortItem('group', e.key, e.value, AppSettings.groupSort.value),
              PopupMenuDivider(),
            ],
            if (key == 'folders') ...[
              PopupMenuItem(value: 'hide', child: Text('إخفاء المجلدات')),
              PopupMenuDivider(),
            ],
            PopupMenuItem(value: 'refresh', child: Text('تحديث المكتبة')),
            PopupMenuItem(value: 'tabs', child: Text('ترتيب الأقسام')),
            PopupMenuItem(value: 'settings', child: Text('الإعدادات')),
          ],
        );
      },
    );
  }
}
