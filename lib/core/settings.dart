import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every tab the home screen can show. [key] is what gets stored.
class TabDef {
  const TabDef(this.key, this.title);
  final String key;
  final String title;
}

const allTabs = [
  TabDef('songs', 'الأغاني'),
  TabDef('albums', 'الألبومات'),
  TabDef('artists', 'الفنانين'),
  TabDef('playlists', 'قوائم التشغيل'),
  TabDef('folders', 'المجلدات'),
  TabDef('lyrics', 'الكلمات'),
  TabDef('mostPlayed', 'الأكثر تشغيلاً'),
  TabDef('recent', 'أضيفت مؤخراً'),
  TabDef('search', 'بحث'),
];

/// User choices that are remembered between runs.
class AppSettings {
  AppSettings._();

  static SharedPreferences? _prefs;

  /// Keys of the tabs the user hid.
  static final ValueNotifier<Set<String>> hiddenTabs =
      ValueNotifier<Set<String>>(<String>{});

  /// Sorting: songs by 'title' | 'artist' | 'added' | 'duration',
  /// albums/artists/folders by 'name' | 'count'.
  static final ValueNotifier<String> songSort = ValueNotifier<String>('title');
  static final ValueNotifier<String> groupSort = ValueNotifier<String>('name');

  /// Folder paths the user hid.
  static final ValueNotifier<Set<String>> hiddenFolders =
      ValueNotifier<Set<String>>(<String>{});

  /// Song ids already checked for lyrics inside the phone (file/.lrc).
  static Set<int> lyricsChecked = <int>{};

  /// Search in the lyrics too from the main search box.
  static final ValueNotifier<bool> searchLyrics = ValueNotifier<bool>(true);

  /// Show the artwork next to songs.
  static final ValueNotifier<bool> showArtwork = ValueNotifier<bool>(true);

  /// Show the mini player at the bottom.
  static final ValueNotifier<bool> showMiniPlayer = ValueNotifier<bool>(true);

  /// 'light' (default), 'dark' or 'system'.
  static final ValueNotifier<String> themeMode = ValueNotifier<String>('light');

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      hiddenTabs.value = (p.getStringList('hiddenTabs') ?? const <String>[]).toSet();
      hiddenFolders.value = (p.getStringList('hiddenFolders') ?? const <String>[]).toSet();
      lyricsChecked = (p.getStringList('lyricsChecked') ?? const <String>[])
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      songSort.value = p.getString('songSort') ?? 'title';
      groupSort.value = p.getString('groupSort') ?? 'name';
      searchLyrics.value = p.getBool('searchLyrics') ?? true;
      showArtwork.value = p.getBool('showArtwork') ?? true;
      showMiniPlayer.value = p.getBool('showMiniPlayer') ?? true;
      themeMode.value = p.getString('themeMode') ?? 'light';
    } catch (_) {
      // Defaults stay.
    }
  }

  static List<TabDef> get visibleTabs {
    final list = allTabs.where((t) => !hiddenTabs.value.contains(t.key)).toList();
    return list.isEmpty ? [allTabs.first] : list;
  }

  static Future<void> setTabHidden(String key, bool hidden) async {
    final next = {...hiddenTabs.value};
    if (hidden) {
      // At least one tab must stay.
      if (next.length >= allTabs.length - 1) return;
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

  static SharedPreferences? get prefs => _prefs;

  static Future<void> setSearchLyrics(bool v) async {
    searchLyrics.value = v;
    await _prefs?.setBool('searchLyrics', v);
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
