import 'dart:async';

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
import 'settings_page.dart';
import 'songs_tab.dart';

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
  int _index = 0;

  static Widget _tabBody(String key) => switch (key) {
        'songs' => const SongsTab(),
        'albums' => const AlbumsTab(),
        'artists' => const ArtistsTab(),
        'playlists' => const PlaylistsTab(),
        'folders' => const FoldersTab(),
        'lyrics' => const LyricsTab(),
        'mostPlayed' => const MostPlayedTab(),
        'recent' => const RecentTab(),
        _ => const SearchTab(),
      };

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('بحث')),
          body: const SearchTab(autofocus: true),
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/settings'),
        builder: (_) => const SettingsPage(),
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
      message = 'الإذن اتقفل من إعدادات الأندرويد. افتح الإعدادات، '
          'ادخل على "الأذونات" وفعّل إذن الموسيقى والصوت، وارجع للتطبيق.';
    } else if (_askedBefore) {
      message = 'من غير الإذن التطبيق مش هيعرف يعرض أغانيك. '
          'اضغط "اسمح بالوصول" وجرب تاني، أو فعّله من الإعدادات.';
    } else {
      message = 'التطبيق محتاج إذن قراءة الأغاني اللي على موبايلك عشان يعرضها. '
          'أندرويد هيسأل عن "الموسيقى والصوت" وعن "الصور والفيديو" كمان، '
          'اسمح بالاتنين (التطبيق مش بيقرا صورك، ده شرط من مكتبة قراءة الأغاني).';
    }
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.library_music_rounded, size: 64),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              if (!_blocked)
                FilledButton(
                  onPressed: _ask,
                  child: const Text('اسمح بالوصول'),
                ),
              if (_blocked || _askedBefore) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _scanner.openSettings,
                  child: const Text('فتح إعدادات التطبيق'),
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_allowed == false) return _permissionScreen();
    return ValueListenableBuilder<Set<String>>(
      valueListenable: AppSettings.hiddenTabs,
      builder: (context, _, __) {
        final tabs = AppSettings.visibleTabs;
        // Up to 4 sections get their own button; the rest sit under "المزيد".
        final main = tabs.length <= 5 ? tabs : tabs.sublist(0, 4);
        final more = tabs.length <= 5 ? <TabDef>[] : tabs.sublist(4);
        final count = main.length + (more.isEmpty ? 0 : 1);
        final index = _index >= count ? 0 : _index;
        final isMore = more.isNotEmpty && index == main.length;
        final title = isMore ? 'المزيد' : main[index].title;
        return Scaffold(
          appBar: AppBar(
            title: Text(title),
            actions: [
              IconButton(
                tooltip: 'بحث',
                icon: const Icon(Icons.search_outlined),
                onPressed: _openSearch,
              ),
              if (_scanning)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                IconButton(
                  tooltip: 'تحديث المكتبة',
                  icon: const Icon(Icons.refresh_outlined),
                  onPressed: _rescan,
                ),
              IconButton(
                tooltip: 'الإعدادات',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openSettings,
              ),
            ],
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              NavigationBar(
                selectedIndex: index,
                onDestinationSelected: (i) => setState(() => _index = i),
                destinations: [
                  for (final t in main)
                    NavigationDestination(
                      icon: Icon(_iconFor(t.key)),
                      selectedIcon: Icon(_iconFor(t.key, filled: true)),
                      label: t.title,
                    ),
                  if (more.isNotEmpty)
                    const NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view_rounded),
                      label: 'المزيد',
                    ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              const _Notices(),
              Expanded(
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(28),
                  clipBehavior: Clip.antiAlias,
                  child: isMore
                      ? _MoreList(
                          tabs: more,
                          builder: _tabBody,
                        )
                      : KeyedSubtree(
                          key: ValueKey(main[index].key),
                          child: _tabBody(main[index].key),
                        ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

IconData _iconFor(String key, {bool filled = false}) => switch (key) {
      'songs' => filled ? Icons.music_note_rounded : Icons.music_note_outlined,
      'albums' => filled ? Icons.album_rounded : Icons.album_outlined,
      'artists' => filled ? Icons.person_rounded : Icons.person_outline_rounded,
      'playlists' => filled ? Icons.queue_music_rounded : Icons.queue_music_outlined,
      'folders' => filled ? Icons.folder_rounded : Icons.folder_outlined,
      'lyrics' => filled ? Icons.lyrics_rounded : Icons.lyrics_outlined,
      'mostPlayed' => filled ? Icons.trending_up_rounded : Icons.trending_up_outlined,
      'recent' => filled ? Icons.schedule_rounded : Icons.schedule_outlined,
      _ => filled ? Icons.search_rounded : Icons.search_outlined,
    };

/// The sections that did not fit in the bottom bar.
class _MoreList extends StatelessWidget {
  const _MoreList({required this.tabs, required this.builder});

  final List<TabDef> tabs;
  final Widget Function(String key) builder;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final t in tabs)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                minVerticalPadding: 16,
                leading: Icon(_iconFor(t.key, filled: true)),
                title: Text(t.title),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(t.title)),
                      body: builder(t.key),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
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
              ? const SizedBox.shrink()
              : MaterialBanner(
                  content: SelectableText(err),
                  actions: [
                    TextButton(
                      onPressed: () => ensureAudio().catchError((Object _) {}),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
        ),
        if ((prev != null || Breadcrumb.previousCrash != null) && !_hidePrevious)
          MaterialBanner(
            content: SelectableText(
              'المرة اللي فاتت التطبيق اتقفل بعد الخطوة: $prev'
              '${Breadcrumb.previousCrash == null ? '' : '\n\n${Breadcrumb.previousCrash}'}',
            ),
            actions: [
              TextButton(
                onPressed: () => setState(() => _hidePrevious = true),
                child: const Text('إخفاء'),
              ),
            ],
          ),
      ],
    );
  }
}
