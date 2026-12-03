import 'package:flutter/material.dart';

import '../core/settings.dart';
import 'folders_settings_page.dart';

/// What the app shows. Every choice is saved right away.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const _Header('الأقسام وترتيبها'),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text('اسحب المقبض لتغيير الترتيب. الأقسام بتظهر فوق بنفس الترتيب.'),
          ),
          ValueListenableBuilder<List<String>>(
            valueListenable: AppSettings.tabOrder,
            builder: (context, _, __) => ValueListenableBuilder<Set<String>>(
              valueListenable: AppSettings.hiddenTabs,
              builder: (context, hidden, _) {
                final tabs = AppSettings.orderedTabs;
                return _Group(
                  children: [
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      onReorder: AppSettings.moveTab,
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          SwitchListTile(
                            key: ValueKey(tabs[i].key),
                            secondary: ReorderableDragStartListener(
                              index: i,
                              child: const Icon(Icons.drag_handle_rounded),
                            ),
                            title: Text(tabs[i].title),
                            value: !hidden.contains(tabs[i].key),
                            onChanged: (v) => AppSettings.setTabHidden(tabs[i].key, !v),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          const _Header('المكتبة'),
          _Group(
            children: [
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: const Text('المجلدات الظاهرة'),
                subtitle: const Text('اختار المجلدات اللي تظهر أغانيها في التطبيق'),
                trailing: const Icon(Icons.chevron_left_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: '/settings/folders'),
                    builder: (_) => const FoldersSettingsPage(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _Header('البحث'),
          _Group(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.searchLyrics,
                builder: (context, v, _) => SwitchListTile(
                  title: const Text('البحث في كلمات الأغاني'),
                  subtitle: const Text(
                    'صندوق البحث يدور في الاسم والفنان والألبوم وكمان في الكلمات المحفوظة',
                  ),
                  value: v,
                  onChanged: AppSettings.setSearchLyrics,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _Header('الشكل'),
          _Group(
            children: [
              ValueListenableBuilder<String>(
                valueListenable: AppSettings.themeMode,
                builder: (context, v, _) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'light', label: Text('فاتح')),
                      ButtonSegment(value: 'dark', label: Text('داكن')),
                      ButtonSegment(value: 'system', label: Text('زي الموبايل')),
                    ],
                    selected: {v},
                    onSelectionChanged: (s) => AppSettings.setThemeMode(s.first),
                  ),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.showArtwork,
                builder: (context, v, _) => SwitchListTile(
                  title: const Text('صور الأغاني والألبومات'),
                  value: v,
                  onChanged: AppSettings.setShowArtwork,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.showMiniPlayer,
                builder: (context, v, _) => SwitchListTile(
                  title: const Text('المشغل المصغر تحت'),
                  value: v,
                  onChanged: AppSettings.setShowMiniPlayer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}
