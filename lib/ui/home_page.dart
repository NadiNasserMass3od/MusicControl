import 'dart:async';

import 'package:flutter/material.dart';

import '../core/breadcrumb.dart';
import '../core/settings.dart';
import '../data/library_scanner.dart';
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

  static Widget _tabBody(String key) => switch (key) {
        'songs' => const SongsTab(),
        'albums' => const AlbumsTab(),
        'artists' => const ArtistsTab(),
        'playlists' => const PlaylistsTab(),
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
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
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
        return DefaultTabController(
          key: ValueKey(tabs.map((t) => t.key).join(',')),
          length: tabs.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('مشغل الموسيقى'),
              actions: [
                IconButton(
                  tooltip: 'بحث',
                  icon: const Icon(Icons.search_rounded),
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
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _rescan,
                  ),
                IconButton(
                  tooltip: 'الإعدادات',
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: _openSettings,
                ),
              ],
              bottom: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [for (final t in tabs) Tab(text: t.title)],
              ),
            ),
            bottomNavigationBar: const MiniPlayer(),
            body: Column(
              children: [
                const _Notices(),
                Expanded(
                  child: TabBarView(
                    children: [for (final t in tabs) _tabBody(t.key)],
                  ),
                ),
              ],
            ),
          ),
        );
      },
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
