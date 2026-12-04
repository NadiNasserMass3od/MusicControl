import 'package:flutter/material.dart';
import '../core/i18n.dart';
import 'design.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/settings.dart';
import '../main.dart';
import 'home_page.dart';
import 'widgets.dart';

/// Settings in grouped rounded cards with grey headings between them.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// Whether writing next to the songs is allowed. Null while checking.
  bool? _allFiles;

  @override
  void initState() {
    super.initState();
    _checkFiles();
  }

  Future<void> _checkFiles() async {
    try {
      final ok = await Permission.manageExternalStorage.isGranted;
      if (mounted) setState(() => _allFiles = ok);
    } catch (_) {
      if (mounted) setState(() => _allFiles = false);
    }
  }

  Future<void> _askFiles() async {
    final st = await Permission.manageExternalStorage.request();
    if (!mounted) return;
    setState(() => _allFiles = st.isGranted);
    if (!st.isGranted) await openAppSettings();
  }

  Future<void> _sleep() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.timer_off_outlined),
              title: Text(tr('إيقاف')),
              onTap: () => Navigator.pop(c, 0),
            ),
            for (final m in [15, 30, 45, 60, 90])
              ListTile(
                leading: Icon(Icons.bedtime_outlined),
                title: Text(tr('بعد $m دقيقة')),
                onTap: () => Navigator.pop(c, m),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !audioReady.value) return;
    audioHandler.setSleepTimer(choice == 0 ? null : Duration(minutes: choice));
    setState(() {});
  }

  Future<void> _pickTheme(String current) async {
    final v = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(tr('الوضع الداكن')),
        children: [
          for (final e in {
            'light': tr('فاتح'),
            'dark': tr('داكن'),
            'system': tr('زي الموبايل'),
          }.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == current ? Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(c, e.key),
            ),
        ],
      ),
    );
    if (v != null) await AppSettings.setThemeMode(v);
  }

  Future<void> _pickLanguage() async {
    final current = AppSettings.language.value;
    final v = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(tr('اللغة')),
        children: [
          for (final e in {'ar': 'العربية', 'en': 'English'}.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == current ? Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(c, e.key),
            ),
        ],
      ),
    );
    if (v == null || v == current || !mounted) return;
    await AppSettings.setLanguage(v);
    if (!mounted) return;
    // Rebuild every screen in the new language.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => HomePage()),
      (r) => false,
    );
  }

  static String _themeName(String v) => switch (v) {
        'dark' => tr('داكن'),
        'system' => tr('زي الموبايل'),
        _ => tr('فاتح'),
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = TextStyle(fontSize: 14, color: scheme.primary);
    return Scaffold(
      appBar: AppBar(title: Text(tr('الإعدادات'))),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          SectionHeading(tr('التشغيل')),
          SettingsCard(
            children: [
              ValueListenableBuilder<DateTime?>(
                valueListenable: audioReady.value
                    ? audioHandler.sleepUntil
                    : ValueNotifier<DateTime?>(null),
                builder: (context, until, _) => ListTile(
                  title: Text(tr('مؤقت النوم')),
                  subtitle: Text(
                    until == null
                        ? tr('إيقاف')
                        : tr('يقف الساعة ${until.hour.toString().padLeft(2, "0")}:${until.minute.toString().padLeft(2, "0")}'),
                    style: accent,
                  ),
                  onTap: _sleep,
                ),
              ),
              _SpeedTile(),
              _SkipSilenceTile(),
            ],
          ),
          SectionHeading(tr('الأقسام والبحث')),
          SettingsCard(
            children: [
              ValueListenableBuilder<List<String>>(
                valueListenable: AppSettings.tabOrder,
                builder: (context, _, __) => ValueListenableBuilder<Set<String>>(
                  valueListenable: AppSettings.hiddenTabs,
                  builder: (context, _, __) => ListTile(
                    title: Text(tr('ترتيب الأقسام')),
                    subtitle: Text(
                      AppSettings.visibleTabs.map((t) => t.title).join(tr('، ')),
                      style: accent,
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        settings: RouteSettings(name: '/settings/tabs'),
                        builder: (_) => TabsSettingsPage(),
                      ),
                    ),
                  ),
                ),
              ),
              ListTile(
                title: Text(tr('إعادة ضبط الترتيب')),
                subtitle: Text(tr('يرجع كل الترتيبات للافتراضي'), style: accent),
                onTap: () async {
                  await AppSettings.resetSorts();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr('اترجعت كل الترتيبات للافتراضي'))),
                  );
                },
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.searchLyrics,
                builder: (context, v, _) => SwitchListTile(
                  title: Text(tr('البحث في كلمات الأغاني')),
                  subtitle: Text(tr('يدور في الاسم والفنان والكلمات المحفوظة')),
                  value: v,
                  onChanged: AppSettings.setSearchLyrics,
                ),
              ),
            ],
          ),
          SectionHeading(tr('عام')),
          SettingsCard(
            children: [
              ValueListenableBuilder<String>(
                valueListenable: AppSettings.themeMode,
                builder: (context, v, _) => ListTile(
                  title: Text(tr('الوضع الداكن')),
                  subtitle: Text(_themeName(v), style: accent),
                  onTap: () => _pickTheme(v),
                ),
              ),
              ValueListenableBuilder<String>(
                valueListenable: AppSettings.accent,
                builder: (context, v, _) => Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('لون التطبيق'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          for (final e in AppSettings.accentColors.entries)
                            GestureDetector(
                              onTap: () => AppSettings.setAccent(e.key),
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: Color(e.value),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: e.key == v
                                        ? Theme.of(context).colorScheme.onSurface
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child: e.key == v
                                    ? const Icon(Icons.check_rounded, color: Colors.white)
                                    : null,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const _ThemePreview(),
                    ],
                  ),
                ),
              ),
              ValueListenableBuilder<String>(
                valueListenable: AppSettings.language,
                builder: (context, v, _) => ListTile(
                  title: Text(tr('اللغة')),
                  subtitle: Text(v == 'en' ? 'English' : 'العربية', style: accent),
                  onTap: _pickLanguage,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.showArtwork,
                builder: (context, v, _) => SwitchListTile(
                  title: Text(tr('صور الأغاني والألبومات')),
                  value: v,
                  onChanged: AppSettings.setShowArtwork,
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.showMiniPlayer,
                builder: (context, v, _) => SwitchListTile(
                  title: Text(tr('المشغل المصغر تحت')),
                  value: v,
                  onChanged: AppSettings.setShowMiniPlayer,
                ),
              ),
            ],
          ),
          SectionHeading(tr('الخصوصية')),
          SettingsCard(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.lyricsInFile,
                builder: (context, on, _) => Column(
                  children: [
                    SwitchListTile(
                      title: Text(tr('حفظ الكلمات في ملف الأغنية')),
                      subtitle: Text(
                        !on
                            ? tr('الكلمات بتتحفظ في التطبيق بس')
                            : _allFiles == true
                                ? tr('الكلمات بتتحفظ في الملف وفي ملف .lrc جنبه')
                                : tr('فعّل الوصول لكل الملفات من تحت'),
                      ),
                      value: on,
                      onChanged: AppSettings.setLyricsInFile,
                    ),
                    if (on && _allFiles != true)
                      ListTile(
                        leading: const Icon(Icons.folder_shared_outlined),
                        title: Text(tr('الوصول لكل الملفات')),
                        subtitle: Text(tr('عشان الكلمات تتكتب جنب الأغاني')),
                        onTap: _askFiles,
                      ),
                  ],
                ),
              ),
              ListTile(
                title: Text(tr('الأذونات')),
                onTap: () => openAppSettings(),
              ),
            ],
          ),
          SizedBox(height: 16),
          SettingsCard(
            children: [
              ListTile(
                title: Text(tr('عن التطبيق')),
                onTap: () => showAboutDialog(
                  context: context,
                  applicationName: tr('مشغل الموسيقى'),
                  children: [
                    Text(tr('بيشغل الأغاني اللي على موبايلك من غير نت. الكلمات بتتجاب لما تطلبها وبتتحفظ عندك.')),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rounded group of rows with thin inset dividers.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(children: children);
}

/// A mock of the mini player in the colour that is chosen right now, so the
/// accent can be judged before leaving the screen.
class _ThemePreview extends StatelessWidget {
  const _ThemePreview();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(32),
        boxShadow: softShadow(scheme),
      ),
      child: Row(
        children: [
          const SizedBox(width: 10),
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.22),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.music_note_rounded,
              size: 22,
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('مشغل الموسيقى'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                Text(
                  tr('مثال'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.play_arrow_rounded, size: 34, color: scheme.onPrimaryContainer),
          const SizedBox(width: 14),
        ],
      ),
    );
  }
}

class _SpeedTile extends StatefulWidget {
  const _SpeedTile();

  @override
  State<_SpeedTile> createState() => _SpeedTileState();
}

class _SpeedTileState extends State<_SpeedTile> {
  late double _v = audioReady.value ? audioHandler.speed : 1.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('سرعة التشغيل'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          Center(
            child: Text(
              '${_v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')}x',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Slider(
              value: _v,
              min: 0.5,
              max: 2.0,
              divisions: 30,
              onChanged: (v) => setState(() => _v = v),
              onChangeEnd: (v) {
                if (audioReady.value) audioHandler.setSpeed(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SkipSilenceTile extends StatefulWidget {
  const _SkipSilenceTile();

  @override
  State<_SkipSilenceTile> createState() => _SkipSilenceTileState();
}

class _SkipSilenceTileState extends State<_SkipSilenceTile> {
  late bool _on = audioReady.value ? audioHandler.skipSilence : false;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: Text(tr('تخطي الصمت بين الأغاني')),
      value: _on,
      onChanged: (v) {
        setState(() => _on = v);
        if (audioReady.value) audioHandler.setSkipSilence(v);
      },
    );
  }
}

/// Reorder the tabs (drag the handle) and choose which ones show.
class TabsSettingsPage extends StatelessWidget {
  const TabsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('ترتيب الأقسام'))),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Text(tr('اسحب المقبض لتغيير الترتيب. الأقسام بتظهر فوق بنفس الترتيب.')),
          ),
          ValueListenableBuilder<List<String>>(
            valueListenable: AppSettings.tabOrder,
            builder: (context, _, __) => ValueListenableBuilder<Set<String>>(
              valueListenable: AppSettings.hiddenTabs,
              builder: (context, hidden, _) {
                final tabs = AppSettings.orderedTabs;
                return SettingsCard(
                  children: [
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      onReorder: AppSettings.moveTab,
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          SwitchListTile(
                            key: ValueKey(tabs[i].key),
                            secondary: ReorderableDragStartListener(
                              index: i,
                              child: Icon(Icons.drag_handle_rounded),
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
        ],
      ),
    );
  }
}
