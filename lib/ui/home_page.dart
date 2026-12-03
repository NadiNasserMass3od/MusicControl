import 'package:flutter/material.dart';

import '../data/database.dart';
import '../main.dart';

/// Empty shell: tabs only. Real content arrives in later stages.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  static const _tabs = [
    'الأغاني',
    'الألبومات',
    'الفنانين',
    'قوائم التشغيل',
    'الأكثر تشغيلاً',
    'أضيفت مؤخراً',
  ];

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مشغل الموسيقى'),
          bottom: TabBar(
            isScrollable: true,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        body: TabBarView(
          children: [for (final t in _tabs) _EmptyTab(title: t)],
        ),
      ),
    );
  }
}

class _EmptyTab extends StatelessWidget {
  const _EmptyTab({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FutureBuilder<List<Song>>(
        future: db.select(db.songs).get(),
        builder: (context, snap) {
          final n = snap.data?.length;
          return Text(n == null ? title : '$title (قاعدة البيانات جاهزة: $n أغنية)');
        },
      ),
    );
  }
}
