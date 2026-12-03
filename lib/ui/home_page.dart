import 'package:flutter/material.dart';

import '../core/breadcrumb.dart';
import '../data/library_scanner.dart';
import '../main.dart';
import 'mini_player.dart';
import 'library_tabs.dart';
import 'playlists_tab.dart';
import 'search_tab.dart';
import 'songs_tab.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final LibraryScanner _scanner = LibraryScanner(db);
  bool? _allowed = true;
  bool _scanning = false;
  bool _askedBefore = false;
  bool _blocked = false;

  static const _tabs = [
    'الأغاني',
    'الألبومات',
    'الفنانين',
    'قوائم التشغيل',
    'الأكثر تشغيلاً',
    'أضيفت مؤخراً',
    'بحث',
  ];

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
    if (state == AppLifecycleState.resumed) _checkAndScan();
  }

  /// Tries the scan directly. The real plugin call decides: if it says the
  /// permission is missing, the permission screen is shown.
  Future<void> _checkAndScan() async {
    await _rescan();
  }

  Future<void> _ask() async {
    try {
      await _scanner.requestPermission();
      final ok = await _scanner.hasPermission();
      final blocked = ok ? false : await _scanner.isBlockedForever();
      if (!mounted) return;
      setState(() {
        _allowed = ok;
        _askedBefore = true;
        _blocked = blocked;
      });
      if (ok) await _rescan();
    } catch (e, s) {
      reportFatal(e, s, 'طلب الإذن');
    }
  }

  Future<void> _rescan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      await _scanner.scan();
      if (mounted) setState(() => _allowed = true);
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
              const Icon(Icons.library_music, size: 64),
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
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مشغل الموسيقى'),
          actions: [
            if (_scanning)
              const Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                tooltip: 'تحديث المكتبة',
                icon: const Icon(Icons.refresh),
                onPressed: _rescan,
              ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        bottomNavigationBar: const MiniPlayer(),
        body: Column(
          children: [
            const _Notices(),
            Expanded(
              child: TabBarView(
                children: [
                  const SongsTab(),
                  const AlbumsTab(),
                  const ArtistsTab(),
                  const PlaylistsTab(),
                  const MostPlayedTab(),
                  const RecentTab(),
                  const SearchTab(),
                ],
              ),
            ),
          ],
        ),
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
        if (prev != null && !_hidePrevious)
          MaterialBanner(
            content: Text('المرة اللي فاتت التطبيق اتقفل بعد الخطوة: $prev'),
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
