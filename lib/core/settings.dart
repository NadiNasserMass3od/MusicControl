import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every tab the home screen can show. [key] is what gets stored.
class TabDef {
  const TabDef(this.key, this.arTitle);
  final String key;
  final String arTitle;

  /// Title in the language the user chose.
  String get title => tr(arTitle);
}

const allTabs = [
  TabDef('favorites', 'المفضلة'),
  TabDef('folders', 'المجلدات'),
  TabDef('playlists', 'قوائم التشغيل'),
  TabDef('songs', 'الأغاني'),
  TabDef('albums', 'الألبومات'),
  TabDef('artists', 'الفنانين'),
  TabDef('mostPlayed', 'الأكثر تشغيلاً'),
  TabDef('recent', 'أضيفت مؤخراً'),
  TabDef('search', 'بحث'),
];

const songSortOptions = {
  'title': 'الاسم',
  'artist': 'الفنان',
  'album': 'الألبوم',
  'added': 'تاريخ الإضافة',
  'duration': 'المدة',
  'size': 'الحجم',
};

/// Sort choices for the queue. 'custom' keeps the order the user built.
const queueSortOptions = {
  'custom': 'ترتيب مخصص',
  'title': 'الاسم',
  'artist': 'الفنان',
  'album': 'الألبوم',
  'added': 'تاريخ الإضافة',
  'duration': 'المدة',
};

const groupSortOptions = {
  'name': 'الاسم',
  'count': 'عدد الأغاني',
  'added': 'تاريخ الإضافة',
  'duration': 'المدة',
  'size': 'الحجم',
};

/// User choices that are remembered between runs.
class AppSettings {
  AppSettings._();

  static SharedPreferences? _prefs;

  /// Keys of the tabs the user hid.
  static final ValueNotifier<Set<String>> hiddenTabs =
      ValueNotifier<Set<String>>(<String>{});

  /// Order of the tabs, as the user arranged them.
  static final ValueNotifier<List<String>> tabOrder =
      ValueNotifier<List<String>>(allTabs.map((t) => t.key).toList());

  /// 'ar' (default) or 'en'.
  static final ValueNotifier<String> language = ValueNotifier<String>('ar');

  /// Ids of the songs the user marked with a heart.
  static final ValueNotifier<Set<int>> favorites = ValueNotifier<Set<int>>(<int>{});

  /// Lyrics text size on the player screen.
  static final ValueNotifier<double> lyricsFontSize = ValueNotifier<double>(22);

  /// Sorting: songs by 'title' | 'artist' | 'added' | 'duration',
  /// albums/artists/folders by 'name' | 'count'.
  static final ValueNotifier<String> songSort = ValueNotifier<String>('title');
  static final ValueNotifier<String> groupSort = ValueNotifier<String>('name');

  /// Folder paths the user hid from tree view: the folder and everything
  /// under it disappears.
  static final ValueNotifier<Set<String>> hiddenFolders =
      ValueNotifier<Set<String>>(<String>{});

  /// Folder paths the user hid from flat view: only the songs sitting directly
  /// in that folder disappear.
  static final ValueNotifier<Set<String>> hiddenFoldersFlat =
      ValueNotifier<Set<String>>(<String>{});

  /// Sort chosen inside one folder, keyed by the folder path, so each folder
  /// keeps its own choice.
  static final ValueNotifier<Map<String, String>> folderSorts =
      ValueNotifier<Map<String, String>>(<String, String>{});

  /// Sort chosen for the queue: 'custom' or one of [queueSortOptions].
  static final ValueNotifier<String> queueSort = ValueNotifier<String>('custom');

  /// Song ids already checked for lyrics inside the phone (file/.lrc).
  static Set<int> lyricsChecked = <int>{};

  /// Search in the lyrics too from the main search box.
  /// Folders tab: true = tree (level by level), false = flat list of every folder.
  static final ValueNotifier<bool> foldersTree = ValueNotifier<bool>(false);

  static final ValueNotifier<bool> searchLyrics = ValueNotifier<bool>(true);

  /// Show the artwork next to songs.
  static final ValueNotifier<bool> showArtwork = ValueNotifier<bool>(true);

  /// Show the mini player at the bottom.
  static final ValueNotifier<bool> showMiniPlayer = ValueNotifier<bool>(true);

  /// 'light' (default), 'dark' or 'system'.
  static final ValueNotifier<String> themeMode = ValueNotifier<String>('light');

  /// Keep the lyrics with the song file (.lrc next to it, and inside the tag).
  static final ValueNotifier<bool> lyricsInFile = ValueNotifier<bool>(true);

  /// Accent palette key, see [accentColors].
  static final ValueNotifier<String> accent = ValueNotifier<String>('blue');

  /// The colour themes: key to accent colour. Light and dark both use them.
  static const Map<String, int> accentColors = {
    'blue': 0xFF1565C0,
    'coral': 0xFFE8452C,
    'green': 0xFF2E7D32,
    'purple': 0xFF6A4CC3,
    'teal': 0xFF00897B,
    'pink': 0xFFD81B60,
  };

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      hiddenTabs.value = (p.getStringList('hiddenTabs') ?? const <String>[]).toSet();
      favorites.value = (p.getStringList('favorites') ?? const <String>[])
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      lyricsFontSize.value = p.getDouble('lyricsFontSize') ?? 22;
      final saved = p.getStringList('tabOrder') ?? const <String>[];
      tabOrder.value = _fullOrder(saved);
      hiddenFolders.value = (p.getStringList('hiddenFolders') ?? const <String>[]).toSet();
      hiddenFoldersFlat.value =
          (p.getStringList('hiddenFoldersFlat') ?? const <String>[]).toSet();
      lyricsChecked = (p.getStringList('lyricsChecked') ?? const <String>[])
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      songSort.value = p.getString('songSort') ?? 'title';
      queueSort.value = p.getString('queueSort') ?? 'custom';
      try {
        final fs = jsonDecode(p.getString('folderSorts') ?? '{}');
        folderSorts.value = (fs is Map)
            ? {for (final e in fs.entries) '${e.key}': '${e.value}'}
            : <String, String>{};
      } catch (_) {
        folderSorts.value = <String, String>{};
      }
      groupSort.value = p.getString('groupSort') ?? 'name';
      searchLyrics.value = p.getBool('searchLyrics') ?? true;
      foldersTree.value = p.getBool('foldersTree') ?? false;
      showArtwork.value = p.getBool('showArtwork') ?? true;
      showMiniPlayer.value = p.getBool('showMiniPlayer') ?? true;
      themeMode.value = p.getString('themeMode') ?? 'light';
      lyricsInFile.value = p.getBool('lyricsInFile') ?? true;
      final a = p.getString('accent');
      accent.value = accentColors.containsKey(a) ? a! : 'blue';
      language.value = p.getString('language') == 'en' ? 'en' : 'ar';
    } catch (_) {
      // Defaults stay.
    }
  }

  /// Saved keys first (only known ones), then any tab not saved yet.
  static List<String> _fullOrder(List<String> saved) {
    final known = allTabs.map((t) => t.key).toSet();
    final out = <String>[];
    for (final k in saved) {
      if (known.contains(k) && !out.contains(k)) out.add(k);
    }
    for (final t in allTabs) {
      if (!out.contains(t.key)) out.add(t.key);
    }
    return out;
  }

  static TabDef _def(String key) => allTabs.firstWhere((t) => t.key == key);

  /// Every tab in the user's order, hidden ones included (for settings).
  static List<TabDef> get orderedTabs =>
      tabOrder.value.map(_def).where((t) => t.key != 'search').toList();

  static List<TabDef> get visibleTabs {
    final list = orderedTabs.where((t) => !hiddenTabs.value.contains(t.key)).toList();
    return list.isEmpty ? [allTabs.first] : list;
  }

  static Future<void> toggleFavorite(int id) async {
    final next = {...favorites.value};
    if (!next.remove(id)) next.add(id);
    favorites.value = next;
    await _prefs?.setStringList('favorites', next.map((e) => '$e').toList());
  }

  /// Adds [ids] to favourites. Returns how many were not there before.
  static Future<int> addFavorites(Iterable<int> ids) async {
    final next = {...favorites.value};
    var added = 0;
    for (final id in ids) {
      if (next.add(id)) added++;
    }
    if (added == 0) return 0;
    favorites.value = next;
    await _prefs?.setStringList('favorites', next.map((e) => '$e').toList());
    return added;
  }

  static Future<void> setLyricsFontSize(double v) async {
    lyricsFontSize.value = v.clamp(14.0, 44.0);
    await _prefs?.setDouble('lyricsFontSize', lyricsFontSize.value);
  }

  /// Moves a visible tab. The list in settings has no search tab, so the
  /// indices are the visible ones, not the stored ones.
  static Future<void> moveTab(int oldIndex, int newIndex) async {
    final next = orderedTabs.map((t) => t.key).toList();
    if (oldIndex < 0 || oldIndex >= next.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final k = next.removeAt(oldIndex);
    next.insert(newIndex.clamp(0, next.length), k);
    if (tabOrder.value.contains('search')) next.add('search');
    tabOrder.value = next;
    await _prefs?.setStringList('tabOrder', next);
  }

  static Future<void> setTabHidden(String key, bool hidden) async {
    final next = {...hiddenTabs.value};
    if (hidden) {
      // At least one tab must stay visible.
      final left = orderedTabs.where((t) => !next.contains(t.key)).length;
      if (left <= 1) return;
      next.add(key);
    } else {
      next.remove(key);
    }
    hiddenTabs.value = next;
    await _prefs?.setStringList('hiddenTabs', next.toList());
  }

  static Future<void> setFolderHidden(String path, bool hidden) async {
    final next = {...hiddenFolders.value};
    if (hidden) {
      next.add(path);
    } else {
      next.remove(path);
    }
    hiddenFolders.value = next;
    await _prefs?.setStringList('hiddenFolders', next.toList());
  }

  static Future<void> setFolderHiddenExact(String path, bool hidden) async {
    final next = {...hiddenFoldersFlat.value};
    if (hidden) {
      next.add(path);
    } else {
      next.remove(path);
    }
    hiddenFoldersFlat.value = next;
    await _prefs?.setStringList('hiddenFoldersFlat', next.toList());
  }

  static Future<void> saveLyricsChecked() async {
    await _prefs?.setStringList(
      'lyricsChecked',
      lyricsChecked.map((e) => '$e').toList(),
    );
  }

  static Future<void> setSongSort(String v) async {
    songSort.value = v;
    await _prefs?.setString('songSort', v);
  }

  static Future<void> setGroupSort(String v) async {
    groupSort.value = v;
    await _prefs?.setString('groupSort', v);
  }

  /// The sort used inside [path]: the folder's own choice, else the global one.
  static String sortForFolder(String path) =>
      folderSorts.value[path] ?? songSort.value;

  static Future<void> setFolderSort(String path, String v) async {
    final next = {...folderSorts.value};
    if (v == songSort.value) {
      next.remove(path);
    } else {
      next[path] = v;
    }
    folderSorts.value = next;
    await _prefs?.setString('folderSorts', jsonEncode(next));
  }

  static Future<void> setQueueSort(String v) async {
    queueSort.value = v;
    await _prefs?.setString('queueSort', v);
  }

  /// Puts every sort back to its default, in every folder too.
  static Future<void> resetSorts() async {
    songSort.value = 'title';
    groupSort.value = 'name';
    queueSort.value = 'custom';
    folderSorts.value = <String, String>{};
    await _prefs?.setString('songSort', 'title');
    await _prefs?.setString('groupSort', 'name');
    await _prefs?.setString('queueSort', 'custom');
    await _prefs?.setString('folderSorts', '{}');
  }

  static SharedPreferences? get prefs => _prefs;

  static Future<void> setFoldersTree(bool v) async {
    foldersTree.value = v;
    await _prefs?.setBool('foldersTree', v);
  }

  static Future<void> setSearchLyrics(bool v) async {
    searchLyrics.value = v;
    await _prefs?.setBool('searchLyrics', v);
  }

  static Future<void> setLanguage(String v) async {
    language.value = v == 'en' ? 'en' : 'ar';
    await _prefs?.setString('language', language.value);
  }

  static Future<void> setLyricsInFile(bool v) async {
    lyricsInFile.value = v;
    await _prefs?.setBool('lyricsInFile', v);
  }

  static Future<void> setAccent(String v) async {
    if (!accentColors.containsKey(v)) return;
    accent.value = v;
    await _prefs?.setString('accent', v);
  }

  static Future<void> setThemeMode(String v) async {
    themeMode.value = v;
    await _prefs?.setString('themeMode', v);
  }

  static Future<void> setShowArtwork(bool v) async {
    showArtwork.value = v;
    await _prefs?.setBool('showArtwork', v);
  }

  static Future<void> setShowMiniPlayer(bool v) async {
    showMiniPlayer.value = v;
    await _prefs?.setBool('showMiniPlayer', v);
  }
}
// Stored with shared_preferences.
