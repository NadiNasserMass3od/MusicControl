import 'package:flutter/material.dart';

import '../data/library_scanner.dart';
import '../main.dart';
import 'songs_tab.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final LibraryScanner _scanner = LibraryScanner(db);
  bool? _allowed;
  bool _scanning = false;

  static const _tabs = [
    'الأغاني',
    'الألبومات',
    'الفنانين',
    'قوائم التشغيل',
    'الأكثر تشغيلاً',
    'أضيفت مؤخراً',
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final ok = await _scanner.hasPermission();
      if (!mounted) return;
      setState(() => _allowed = ok);
      if (ok) await _rescan();
    } catch (e, s) {
      reportFatal(e, s, 'الإذن والمسح');
    }
  }

  Future<void> _ask() async {
    final ok = await _scanner.requestPermission();
    if (!mounted) return;
    setState(() => _allowed = ok);
    if (ok) await _rescan();
  }

  Future<void> _rescan() async {
    setState(() => _scanning = true);
    try {
      await _scanner.scan();
    } catch (e, s) {
      reportFatal(e, s, 'مسح المكتبة');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_allowed == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_allowed == false) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.library_music, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'التطبيق محتاج إذن قراءة الأغاني اللي على موبايلك عشان يعرضها.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _ask, child: const Text('اسمح بالوصول')),
              ],
            ),
          ),
        ),
      );
    }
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
        body: TabBarView(
          children: [
            const SongsTab(),
            for (final t in _tabs.skip(1)) Center(child: Text(t)),
          ],
        ),
      ),
    );
  }
}
